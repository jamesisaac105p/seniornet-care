;; SeniorNet: Blockchain Elder Care Coordination
;; One-contract implementation for elder/caregiver registration, assignments, and task scheduling.
;; No cross-contract calls. No traits. Clean and simple core functionality.

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Constants and error codes
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-constant ERR-NOT-REGISTERED u100)
(define-constant ERR-NOT-ACTIVE     u101)
(define-constant ERR-ALREADY-REG    u102)
(define-constant ERR-NOT-AUTHZ      u103)
(define-constant ERR-DESC-TOO-LONG  u104)
(define-constant ERR-BAD-STATUS     u105)
(define-constant ERR-TASK-NOT-FOUND u106)
(define-constant ERR-LIST-FULL      u107)

;; Task status enum values
(define-constant STATUS-PENDING   u0)
(define-constant STATUS-COMPLETED u1)
(define-constant STATUS-CANCELLED u2)

;; Bounds
(define-constant MAX-NAME-LEN u48)
(define-constant MAX-DESC-LEN u180)
(define-constant MAX-ELDER-TASKS u1024)
(define-constant MAX-CAREGIVER-TASKS u1024)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Data variables and maps
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-data-var next-task-id uint u0)

;; Elders: principal -> { name, dob, active }
(define-map elders principal
  {
    name: (string-ascii 48),
    dob: uint,
    active: bool
  }
)

;; Caregivers: principal -> { name, active }
(define-map caregivers principal
  {
    name: (string-ascii 48),
    active: bool
  }
)

;; Authorization between elder and caregiver
(define-map auth
  { elder: principal, caregiver: principal }
  { authorized: bool, accepted: bool }
)

;; Tasks by numeric id
(define-map tasks uint
  {
    elder: principal,
    caregiver: (optional principal),
    when: uint,                      ;; timestamp (block-time or epoch seconds as uint)
    desc: (string-ascii 180),
    status: uint,                    ;; 0=pending,1=completed,2=cancelled
    created-by: principal
  }
)

;; Index lists removed to keep types simple and avoid list capacity issues.

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Helpers (private)
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-private (is-elder-registered (who principal))
  (is-some (map-get? elders who))
)

(define-private (is-caregiver-registered (who principal))
  (is-some (map-get? caregivers who))
)

(define-private (assert-elder-active (who principal))
  (match (map-get? elders who)
    elder-row (if (get active elder-row)
                   (ok true)
                   (err ERR-NOT-ACTIVE))
    (err ERR-NOT-REGISTERED)
  )
)

(define-private (assert-caregiver-active (who principal))
  (match (map-get? caregivers who)
    cg-row (if (get active cg-row)
                (ok true)
                (err ERR-NOT-ACTIVE))
    (err ERR-NOT-REGISTERED)
  )
)

(define-private (assert-desc-len-ok (d (string-ascii 180)))
  (if (<= (len d) MAX-DESC-LEN)
      (ok true)
      (err ERR-DESC-TOO-LONG))
)

(define-private (assert-status-valid (s uint))
  (if (or (is-eq s STATUS-PENDING)
          (or (is-eq s STATUS-COMPLETED)
              (is-eq s STATUS-CANCELLED)))
      (ok true)
      (err ERR-BAD-STATUS))
)

(define-read-only (is-authorized? (elder principal) (cg principal))
  (let ((row (map-get? auth { elder: elder, caregiver: cg })))
    (match row
      r (and (get authorized r) (get accepted r))
      false))
)


;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Registration and profile management
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-public (register-elder (name (string-ascii 48)) (dob uint))
  (begin
    (if (> (len name) MAX-NAME-LEN)
        (err ERR-DESC-TOO-LONG)
        (if (is-some (map-get? elders tx-sender))
            (err ERR-ALREADY-REG)
            (begin
              (map-set elders tx-sender { name: name, dob: dob, active: true })
              (ok true))))
  )
)

(define-public (set-elder-active (active bool))
  (begin
    (match (map-get? elders tx-sender)
      row (begin
            (map-set elders tx-sender { name: (get name row), dob: (get dob row), active: active })
            (ok true))
      (err ERR-NOT-REGISTERED))
  )
)

(define-public (register-caregiver (name (string-ascii 48)))
  (begin
    (if (> (len name) MAX-NAME-LEN)
        (err ERR-DESC-TOO-LONG)
        (if (is-some (map-get? caregivers tx-sender))
            (err ERR-ALREADY-REG)
            (begin
              (map-set caregivers tx-sender { name: name, active: true })
              (ok true))))
  )
)

(define-public (set-caregiver-active (active bool))
  (begin
    (match (map-get? caregivers tx-sender)
      row (begin
            (map-set caregivers tx-sender { name: (get name row), active: active })
            (ok true))
      (err ERR-NOT-REGISTERED))
  )
)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Authorization lifecycle (elder -> caregiver)
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-public (authorize-caregiver (care principal))
  (begin
    (try! (assert-elder-active tx-sender))
    (try! (assert-caregiver-active care))
    (map-set auth { elder: tx-sender, caregiver: care } { authorized: true, accepted: false })
    (ok true)
  )
)

(define-public (accept-authorization (elder principal))
  (begin
    (try! (assert-caregiver-active tx-sender))
    (match (map-get? auth { elder: elder, caregiver: tx-sender })
      row (if (get authorized row)
              (begin
                (map-set auth { elder: elder, caregiver: tx-sender } { authorized: true, accepted: true })
                (ok true))
              (err ERR-NOT-AUTHZ))
      (err ERR-NOT-AUTHZ))
  )
)

(define-public (revoke-authorization (other principal))
  (begin
    (if (is-some (map-get? elders tx-sender))
        (begin
          (map-delete auth { elder: tx-sender, caregiver: other })
          (ok true))
        (if (is-some (map-get? caregivers tx-sender))
            (begin
              (map-delete auth { elder: other, caregiver: tx-sender })
              (ok true))
            (err ERR-NOT-REGISTERED)))
  )
)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Task management
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-public (create-task (elder principal)
                            (when uint)
                            (desc (string-ascii 180))
                            (assigned (optional principal)))
  (begin
    (try! (assert-desc-len-ok desc))
    ;; Determine caller permissions and final assignment
    (if (is-eq elder tx-sender)
        (begin
          (try! (assert-elder-active elder))
          (let ((tid (var-get next-task-id))
                (final-assigned assigned))
            (begin
              (map-set tasks tid {
                elder: elder,
                caregiver: final-assigned,
                when: when,
                desc: desc,
                status: STATUS-PENDING,
                created-by: tx-sender
              })
(var-set next-task-id (+ tid u1))
              (ok tid))))
        ;; else caregiver caller path
        (begin
          (try! (assert-caregiver-active tx-sender))
          (if (is-authorized? elder tx-sender)
              (let ((tid (var-get next-task-id))
                    (final-assigned (if (is-some assigned) assigned (some tx-sender))))
                (begin
                  ;; ensure final-assigned is active and authorized if some
(try!
                  (match final-assigned
                    carep (begin
                            (try! (assert-caregiver-active carep))
                            (if (is-authorized? elder carep)
                                (ok true)
                                (err ERR-NOT-AUTHZ)))
                    (ok true)))
                  (map-set tasks tid {
                    elder: elder,
                    caregiver: final-assigned,
                    when: when,
                    desc: desc,
                    status: STATUS-PENDING,
                    created-by: tx-sender
                  })
(var-set next-task-id (+ tid u1))
                  (ok tid)))
              (err ERR-NOT-AUTHZ))))
  )
)

(define-public (reassign-task (task-id uint) (new-care (optional principal)))
  (begin
(match (map-get? tasks task-id)
      row (if (is-eq (get elder row) tx-sender)
              (begin
                ;; Validate new-care if some
(try!
                (match new-care
                  carep (begin
                          (try! (assert-caregiver-active carep))
                          (if (is-authorized? (get elder row) carep)
                              (ok true)
                              (err ERR-NOT-AUTHZ)))
                  (ok true)))
                (map-set tasks task-id {
                  elder: (get elder row),
                  caregiver: new-care,
                  when: (get when row),
                  desc: (get desc row),
                  status: (get status row),
                  created-by: (get created-by row)
                })
;; Note: index maintenance omitted for simplicity.
                (ok true))
              (err ERR-NOT-AUTHZ))
      (err ERR-TASK-NOT-FOUND))
  )
)

(define-private (assert-can-update (row { elder: principal, caregiver: (optional principal) }) (caller principal))
  (if (or (is-eq (get elder row) caller)
          (match (get caregiver row)
            cg (is-authorized? (get elder row) cg)
            (is-authorized? (get elder row) caller)))
      (ok true)
      (err ERR-NOT-AUTHZ))
)

(define-public (set-task-status (task-id uint) (new-status uint))
  (begin
    (try! (assert-status-valid new-status))
(match (map-get? tasks task-id)
      row (begin
            (try! (assert-can-update { elder: (get elder row), caregiver: (get caregiver row) } tx-sender))
            (map-set tasks task-id {
              elder: (get elder row),
              caregiver: (get caregiver row),
              when: (get when row),
              desc: (get desc row),
              status: new-status,
              created-by: (get created-by row)
            })
            (ok true))
      (err ERR-TASK-NOT-FOUND))
  )
)

(define-public (complete-task (task-id uint))
  (begin
(match (map-get? tasks task-id)
      row (begin
            (try! (assert-can-update { elder: (get elder row), caregiver: (get caregiver row) } tx-sender))
            (map-set tasks task-id {
              elder: (get elder row),
              caregiver: (get caregiver row),
              when: (get when row),
              desc: (get desc row),
              status: STATUS-COMPLETED,
              created-by: (get created-by row)
            })
            (ok true))
      (err ERR-TASK-NOT-FOUND))
  )
)

(define-public (cancel-task (task-id uint))
  (begin
(match (map-get? tasks task-id)
      row (begin
            (try! (assert-can-update { elder: (get elder row), caregiver: (get caregiver row) } tx-sender))
            (map-set tasks task-id {
              elder: (get elder row),
              caregiver: (get caregiver row),
              when: (get when row),
              desc: (get desc row),
              status: STATUS-CANCELLED,
              created-by: (get created-by row)
            })
            (ok true))
      (err ERR-TASK-NOT-FOUND))
  )
)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; Read-only views
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(define-read-only (get-elder (who principal))
  (map-get? elders who)
)

(define-read-only (get-caregiver (who principal))
  (map-get? caregivers who)
)

(define-read-only (get-task (task-id uint))
  (map-get? tasks task-id)
)


(define-read-only (get-next-task-id)
  (var-get next-task-id)
)

(define-read-only (has-authorization? (elder principal) (care principal))
  (is-authorized? elder care)
)

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;; End of contract
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
