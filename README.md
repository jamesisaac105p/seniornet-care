
## Goals
- Register elders and caregivers with minimal metadata.
- Assign caregivers to elders.
- Create and manage scheduled care tasks (time, description, status).
- Track task ownership, authorization, and activity.
- Provide read-only views for counts and lookups.

## Roles
- Admin (contract deployer): can activate/deactivate profiles and manage assignments.
- Elder: can self-register, create/cancel tasks for themselves, and mark them complete.
- Caregiver: can self-register, accept assignment to elders, and manage tasks they are assigned to.

## Core Concepts
- Task: A scheduled item with an ID, elder, optional caregiver, timestamp (u128), description, and status (pending/completed/cancelled).
- Assignment: Relationship that authorizes a caregiver to manage tasks for a specific elder.
- Lists: For efficient lookup, the contract maintains lists of task IDs per elder and per caregiver.

## Constraints and Design Choices
- No cross-contract calls or trait usage.
- One Clarity contract file implementing the whole feature set.
- Simple data validation (e.g., description length caps) to keep logic straightforward.
- Read-only functions expose useful summaries.

## Build and Check
- Project bootstrapped with Clarinet.
- One contract file in `contracts/`.
- Run `clarinet check` to validate.

## Files
- `Clarinet.toml`: Clarinet configuration
- `package.json`: NPM scripts and dev tooling
- `contracts/seniornet.clar`: The SeniorNet contract
- `docs/`: Repo metadata for PRs/commits

## Quick Start
1. Ensure you have Clarinet installed.
2. Run `clarinet check` in the project root.
3. Review `contracts/seniornet.clar` for the on-chain API.

## Security
- On-chain data is public; store only necessary info.
- Authorization checks are enforced for all state-changing functions.

## License
MIT
