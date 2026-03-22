# Silicon

Hardware Design IP Registry on the Stacks blockchain. Silicon provides on-chain registration, versioning, and lifecycle management for PCB layouts, chip architectures, and component configurations. Every design entry tracks ownership, collaborators, revision history, and review status — giving hardware engineers a tamper-proof audit trail for their intellectual property.

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Constants Reference](#constants-reference)
- [Error Codes](#error-codes)
- [Contract Functions](#contract-functions)
  - [Design Management](#design-management)
  - [Ownership Transfer](#ownership-transfer)
  - [Collaborator Management](#collaborator-management)
  - [Revision Management](#revision-management)
  - [Revision Annotations](#revision-annotations)
  - [Read-Only Functions](#read-only-functions)
- [Data Structures](#data-structures)
- [Installation](#installation)
- [Running Tests](#running-tests)
- [Deployment](#deployment)
- [Usage Examples](#usage-examples)
- [Security Considerations](#security-considerations)
- [License](#license)

---

## Overview

Silicon stores hardware design records directly on the Stacks blockchain. Each design entry holds metadata such as name, description, category, and license type. Revisions are committed as numbered snapshots that reference a SHA-256 content hash pointing to the actual design files stored off-chain (e.g., IPFS). The contract enforces a clear permission model: only the design owner or approved collaborators may modify a record, and a frozen design cannot be changed by anyone.

---

## Features

- **Design Registration** — Create an on-chain record for any hardware design with category, license, and tag metadata.
- **Revision Tracking** — Commit numbered revisions with content hashes, parent-revision branching, file counts, and checksums.
- **Lifecycle Status** — Progress revisions through Draft, Review, Approved, and Deprecated states.
- **Collaborator Access Control** — Owners grant or revoke write access for additional principals.
- **Two-Step Ownership Transfer** — Propose and accept transfers to prevent accidental ownership loss.
- **Design Freezing** — Irreversibly lock a design so no further modifications are permitted.
- **Revision Annotations** — Attach textual QA notes or comments to any revision.
- **Owner Index** — Look up all design IDs registered by a given owner address.
- **Human-Readable Labels** — Read-only helpers translate numeric status and category codes to strings.

---

## Constants Reference

### Design Categories

| Constant | Value | Description |
|---|---|---|
| `CATEGORY-PCB` | `u1` | Printed circuit board layout |
| `CATEGORY-CHIP` | `u2` | Chip / silicon architecture |
| `CATEGORY-COMPONENT` | `u3` | Individual component configuration |
| `CATEGORY-SYSTEM` | `u4` | Full system design |

### Revision Statuses

| Constant | Value | Description |
|---|---|---|
| `STATUS-DRAFT` | `u1` | Work in progress |
| `STATUS-REVIEW` | `u2` | Submitted for peer review |
| `STATUS-APPROVED` | `u3` | Formally approved |
| `STATUS-DEPRECATED` | `u4` | No longer active |

### License Types

| Constant | Value | Description |
|---|---|---|
| `LICENSE-PROPRIETARY` | `u1` | All rights reserved |
| `LICENSE-OPEN` | `u2` | Open / permissive license |
| `LICENSE-RESTRICTED` | `u3` | Restricted redistribution |

---

## Error Codes

| Constant | Code | Trigger Condition |
|---|---|---|
| `ERR-NOT-AUTHORIZED` | `u100` | Caller lacks write permission |
| `ERR-DESIGN-NOT-FOUND` | `u101` | Design ID does not exist |
| `ERR-REVISION-NOT-FOUND` | `u102` | Revision number does not exist |
| `ERR-ALREADY-EXISTS` | `u103` | Record already present |
| `ERR-INVALID-PARAMS` | `u104` | One or more parameters failed validation |
| `ERR-NOT-OWNER` | `u105` | Caller is not the design owner |
| `ERR-FROZEN` | `u106` | Design is frozen and immutable |
| `ERR-INVALID-STATUS` | `u107` | Status code is not recognized |
| `ERR-TRANSFER-DENIED` | `u108` | No pending transfer or wrong acceptor |
| `ERR-COLLABORATOR-EXISTS` | `u109` | Collaborator is already registered |
| `ERR-COLLABORATOR-MISSING` | `u110` | Collaborator is not registered |

---

## Contract Functions

### Design Management

---

#### `register-design`

Registers a new hardware design IP entry and returns the assigned design ID.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `name` | `(string-ascii 128)` | Human-readable design name (must be non-empty) |
| `description` | `(string-ascii 512)` | Full description of the design |
| `category` | `uint` | One of the `CATEGORY-*` constants |
| `license-type` | `uint` | One of the `LICENSE-*` constants |
| `tags` | `(string-ascii 256)` | Comma-separated or freeform tag string |

**Returns** `(ok uint)` — the new design ID, or an error response.

**Access** — Any principal.

**Errors**
- `ERR-INVALID-PARAMS` — category or license code is not valid, or name is empty.

---

#### `update-design-metadata`

Updates the description and tags on an existing design. The name and category are immutable after registration.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `design-id` | `uint` | Target design ID |
| `description` | `(string-ascii 512)` | New description |
| `tags` | `(string-ascii 256)` | New tag string |

**Returns** `(ok true)` or an error response.

**Access** — Owner or any approved collaborator.

**Errors**
- `ERR-DESIGN-NOT-FOUND` — design ID does not exist.
- `ERR-NOT-AUTHORIZED` — caller is neither owner nor collaborator.
- `ERR-FROZEN` — design is frozen.

---

#### `set-license`

Changes the license type recorded for a design.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `design-id` | `uint` | Target design ID |
| `license-type` | `uint` | One of the `LICENSE-*` constants |

**Returns** `(ok true)` or an error response.

**Access** — Owner only.

**Errors**
- `ERR-DESIGN-NOT-FOUND`
- `ERR-NOT-OWNER`
- `ERR-FROZEN`
- `ERR-INVALID-PARAMS` — unrecognized license code.

---

#### `freeze-design`

Permanently freezes a design. Once frozen, no function that mutates the design or its revisions will succeed. This action is irreversible.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `design-id` | `uint` | Target design ID |

**Returns** `(ok true)` or an error response.

**Access** — Owner only.

**Errors**
- `ERR-DESIGN-NOT-FOUND`
- `ERR-NOT-OWNER`
- `ERR-FROZEN` — already frozen.

---

### Ownership Transfer

---

#### `propose-transfer`

Opens a pending transfer request for a design, nominating a new owner. The current owner retains control until the new owner calls `accept-transfer`.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `design-id` | `uint` | Target design ID |
| `new-owner` | `principal` | Address of the proposed new owner |

**Returns** `(ok true)` or an error response.

**Access** — Owner only.

**Errors**
- `ERR-DESIGN-NOT-FOUND`
- `ERR-NOT-OWNER`
- `ERR-FROZEN`
- `ERR-INVALID-PARAMS` — proposed owner is the same as the current owner.

---

#### `accept-transfer`

Completes an ownership transfer. Must be called by the exact principal nominated in `propose-transfer`. Updates the owner field and indexes the design under the new owner address.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `design-id` | `uint` | Target design ID |

**Returns** `(ok true)` or an error response.

**Access** — Proposed new owner only.

**Errors**
- `ERR-DESIGN-NOT-FOUND`
- `ERR-TRANSFER-DENIED` — no pending request, or caller does not match.
- `ERR-FROZEN`

---

#### `cancel-transfer`

Withdraws a pending ownership transfer request before it has been accepted.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `design-id` | `uint` | Target design ID |

**Returns** `(ok true)` or an error response.

**Access** — Owner only.

**Errors**
- `ERR-NOT-OWNER`
- `ERR-TRANSFER-DENIED` — no pending request exists.

---

### Collaborator Management

---

#### `add-collaborator`

Grants write access to a principal for a specific design. Collaborators may commit revisions and update metadata but cannot freeze the design, change the license, or manage ownership.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `design-id` | `uint` | Target design ID |
| `collaborator` | `principal` | Address to grant access to |

**Returns** `(ok true)` or an error response.

**Access** — Owner only.

**Errors**
- `ERR-DESIGN-NOT-FOUND`
- `ERR-NOT-OWNER`
- `ERR-FROZEN`
- `ERR-INVALID-PARAMS` — collaborator address is the owner address.
- `ERR-COLLABORATOR-EXISTS` — already registered.

---

#### `remove-collaborator`

Revokes write access for a collaborator.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `design-id` | `uint` | Target design ID |
| `collaborator` | `principal` | Address to remove |

**Returns** `(ok true)` or an error response.

**Access** — Owner only.

**Errors**
- `ERR-NOT-OWNER`
- `ERR-COLLABORATOR-MISSING` — not currently registered.

---

### Revision Management

---

#### `commit-revision`

Creates a new revision snapshot for a design. Revisions are auto-numbered sequentially starting at 1. The content hash should be the SHA-256 digest of the design file bundle stored off-chain.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `design-id` | `uint` | Target design ID |
| `title` | `(string-ascii 128)` | Short revision title (must be non-empty) |
| `notes` | `(string-ascii 512)` | Change notes or commit message |
| `content-hash` | `(buff 32)` | SHA-256 hash of the off-chain design files |
| `parent-revision` | `uint` | Revision this branches from; use `u0` for no parent |
| `file-count` | `uint` | Number of files included in this revision |
| `checksum` | `(string-ascii 64)` | Hex-encoded checksum of the revision archive |

**Returns** `(ok uint)` — the new revision number, or an error response.

**Access** — Owner or any approved collaborator.

**Errors**
- `ERR-DESIGN-NOT-FOUND`
- `ERR-NOT-AUTHORIZED`
- `ERR-FROZEN`
- `ERR-INVALID-PARAMS` — title is empty.
- `ERR-REVISION-NOT-FOUND` — `parent-revision` is non-zero but does not exist.

---

#### `set-revision-status`

Advances or changes the lifecycle status of a specific revision.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `design-id` | `uint` | Target design ID |
| `revision` | `uint` | Revision number |
| `new-status` | `uint` | One of the `STATUS-*` constants |

**Returns** `(ok true)` or an error response.

**Access** — Design owner or the author of that specific revision.

**Errors**
- `ERR-DESIGN-NOT-FOUND`
- `ERR-REVISION-NOT-FOUND`
- `ERR-NOT-AUTHORIZED`
- `ERR-FROZEN`
- `ERR-INVALID-STATUS` — unrecognized status code.

---

### Revision Annotations

---

#### `add-annotation`

Attaches a text note to a specific revision, such as a QA comment, review finding, or sign-off message. Annotations are append-only and indexed sequentially per revision.

**Parameters**

| Name | Type | Description |
|---|---|---|
| `design-id` | `uint` | Target design ID |
| `revision` | `uint` | Revision number to annotate |
| `note` | `(string-ascii 512)` | Annotation text (must be non-empty) |

**Returns** `(ok uint)` — the annotation ID, or an error response.

**Access** — Owner or any approved collaborator.

**Errors**
- `ERR-DESIGN-NOT-FOUND`
- `ERR-REVISION-NOT-FOUND`
- `ERR-NOT-AUTHORIZED`
- `ERR-INVALID-PARAMS` — note is empty.

---

### Read-Only Functions

These functions do not modify state and can be called for free without a transaction.

---

#### `get-design`

Returns the full design record for a given ID, or `none` if it does not exist.

**Parameters** — `design-id: uint`

**Returns** `(optional { owner, name, description, category, license-type, is-frozen, latest-revision, revision-count, created-at, updated-at, tags })`

---

#### `get-revision`

Returns the full revision record for a given design ID and revision number.

**Parameters** — `design-id: uint`, `revision: uint`

**Returns** `(optional { author, revision-number, title, notes, content-hash, parent-revision, status, created-at, file-count, checksum })`

---

#### `get-latest-revision`

Returns the revision record for the most recently committed revision of a design.

**Parameters** — `design-id: uint`

**Returns** `(optional revision-record)` or `none` if the design has no revisions or does not exist.

---

#### `get-collaborator-info`

Returns metadata about when and by whom a collaborator was added.

**Parameters** — `design-id: uint`, `collaborator: principal`

**Returns** `(optional { added-at: uint, added-by: principal })`

---

#### `get-annotation`

Returns a single annotation by design ID, revision, and annotation ID.

**Parameters** — `design-id: uint`, `revision: uint`, `annotation-id: uint`

**Returns** `(optional { author: principal, note: string-ascii, created-at: uint })`

---

#### `get-annotation-count`

Returns the number of annotations attached to a revision.

**Parameters** — `design-id: uint`, `revision: uint`

**Returns** `{ count: uint }`

---

#### `get-transfer-request`

Returns the pending transfer request for a design, if one exists.

**Parameters** — `design-id: uint`

**Returns** `(optional { proposed-owner: principal, requested-at: uint })`

---

#### `get-owner-design-count`

Returns the number of designs registered by a given owner.

**Parameters** — `owner: principal`

**Returns** `{ count: uint }`

---

#### `get-owner-design-at`

Returns the design ID at a specific position in an owner's index, enabling paginated enumeration.

**Parameters** — `owner: principal`, `index: uint`

**Returns** `(optional { design-id: uint })`

---

#### `get-total-designs`

Returns the total number of designs ever registered.

**Returns** `uint`

---

#### `get-total-revisions`

Returns the total number of revisions ever committed across all designs.

**Returns** `uint`

---

#### `get-next-design-id`

Returns the design ID that will be assigned to the next registered design.

**Returns** `uint`

---

#### `can-write-design`

Returns whether a given principal has write access (owner or collaborator) to a design.

**Parameters** — `design-id: uint`, `caller: principal`

**Returns** `bool`

---

#### `status-label`

Translates a numeric status code to its string label.

**Parameters** — `status: uint`

**Returns** `(string-ascii 10)` — one of `"draft"`, `"review"`, `"approved"`, `"deprecated"`, or `"unknown"`.

---

#### `category-label`

Translates a numeric category code to its string label.

**Parameters** — `category: uint`

**Returns** `(string-ascii 10)` — one of `"pcb"`, `"chip"`, `"component"`, `"system"`, or `"unknown"`.

---

## Data Structures

### designs map

Keyed by `{ design-id: uint }`.

| Field | Type | Description |
|---|---|---|
| `owner` | `principal` | Current owner address |
| `name` | `(string-ascii 128)` | Design name |
| `description` | `(string-ascii 512)` | Design description |
| `category` | `uint` | Category constant |
| `license-type` | `uint` | License constant |
| `is-frozen` | `bool` | Whether the design is locked |
| `latest-revision` | `uint` | Highest committed revision number |
| `revision-count` | `uint` | Total number of committed revisions |
| `created-at` | `uint` | Block height at registration |
| `updated-at` | `uint` | Block height of last modification |
| `tags` | `(string-ascii 256)` | Freeform tag string |

### revisions map

Keyed by `{ design-id: uint, revision: uint }`.

| Field | Type | Description |
|---|---|---|
| `author` | `principal` | Principal that committed this revision |
| `revision-number` | `uint` | Monotonically increasing revision number |
| `title` | `(string-ascii 128)` | Short title |
| `notes` | `(string-ascii 512)` | Change notes |
| `content-hash` | `(buff 32)` | SHA-256 of off-chain design files |
| `parent-revision` | `uint` | Parent revision for branching; `u0` means none |
| `status` | `uint` | Lifecycle status constant |
| `created-at` | `uint` | Block height at commit |
| `file-count` | `uint` | Number of files in the revision |
| `checksum` | `(string-ascii 64)` | Hex-encoded archive checksum |

### collaborators map

Keyed by `{ design-id: uint, collaborator: principal }`.

| Field | Type | Description |
|---|---|---|
| `added-at` | `uint` | Block height when added |
| `added-by` | `principal` | Owner who granted access |

### transfer-requests map

Keyed by `{ design-id: uint }`.

| Field | Type | Description |
|---|---|---|
| `proposed-owner` | `principal` | Address nominated to receive ownership |
| `requested-at` | `uint` | Block height of the proposal |

### revision-annotations map

Keyed by `{ design-id: uint, revision: uint, annotation-id: uint }`.

| Field | Type | Description |
|---|---|---|
| `author` | `principal` | Principal who wrote the annotation |
| `note` | `(string-ascii 512)` | Annotation text |
| `created-at` | `uint` | Block height when added |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0 or later
- [Node.js](https://nodejs.org/) v18 or later (for test tooling)
- Git

### Clone and Initialize

```bash
git clone https://github.com/your-org/silicon.git
cd silicon
clarinet check
```

`clarinet check` parses all Clarity files and reports any syntax or type errors. A clean output confirms the contract is valid.

### Project Structure

```
silicon/
  contracts/
    silicon.clar          # Main contract
  tests/
    silicon.test.ts       # Clarinet test suite
  Clarinet.toml           # Project manifest
  settings/
    Devnet.toml           # Local devnet configuration
    Testnet.toml          # Testnet deployment configuration
    Mainnet.toml          # Mainnet deployment configuration
```

---

## Running Tests

```bash
clarinet test
```

To run a specific test file with verbose output:

```bash
clarinet test tests/silicon.test.ts --reporter verbose
```

To open the interactive REPL for manual exploration:

```bash
clarinet console
```

Inside the console you can call any contract function directly:

```
>> (contract-call? .silicon register-design "My PCB" "A four-layer board" u1 u1 "pcb,stm32")
(ok u1)
```

---

## Deployment

### Devnet (local)

Start a local Stacks devnet node and deploy all contracts in `Clarinet.toml`:

```bash
clarinet integrate
```

The contract will be deployed to the address configured in `settings/Devnet.toml` under `[accounts.deployer]`.

### Testnet

1. Fund the deployer wallet with testnet STX from the [Stacks faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).
2. Configure `settings/Testnet.toml` with the deployer mnemonic.
3. Deploy:

```bash
clarinet deployments apply --devnet        # generate the plan first
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

The Hiro CLI alternative using `stacks-cli`:

```bash
stx deploy_contract silicon.clar silicon \
  --testnet \
  --fee 2000 \
  --nonce <nonce> \
  --privateKey <deployer-private-key>
```

### Mainnet

Replace `--testnet` with `--mainnet` in the commands above. Confirm the deployment transaction fee before broadcasting. Once deployed, the `CONTRACT-OWNER` constant is permanently set to the deployer address and cannot be changed.

---

## Usage Examples

### Register a PCB Design

```clarity
(contract-call? .silicon register-design
  "Sensor Hub v1"
  "Four-layer PCB for environmental sensor aggregation"
  u1       ;; CATEGORY-PCB
  u1       ;; LICENSE-PROPRIETARY
  "pcb,sensor,stm32,i2c"
)
;; Returns (ok u1)
```

### Commit the First Revision

```clarity
(contract-call? .silicon commit-revision
  u1                                                ;; design-id
  "Initial layout"                                  ;; title
  "Routed power planes and signal layers"           ;; notes
  0x<32-byte-sha256-of-gerber-files>                ;; content-hash
  u0                                                ;; no parent revision
  u12                                               ;; file-count
  "a1b2c3d4..."                                     ;; checksum
)
;; Returns (ok u1) — revision 1
```

### Advance a Revision to Review

```clarity
(contract-call? .silicon set-revision-status u1 u1 u2)
;; STATUS-REVIEW = u2
;; Returns (ok true)
```

### Add a Collaborator

```clarity
(contract-call? .silicon add-collaborator
  u1
  'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ
)
;; Returns (ok true)
```

### Propose an Ownership Transfer

```clarity
(contract-call? .silicon propose-transfer
  u1
  'SP3FBR2AGK5H9QBDH3EEN6DF8EK8JY7RX8QJ5SVTE
)
;; Returns (ok true)
```

The nominated principal then accepts:

```clarity
(contract-call? .silicon accept-transfer u1)
;; Returns (ok true)
```

### Freeze a Design

```clarity
(contract-call? .silicon freeze-design u1)
;; Returns (ok true) — no further changes possible
```

---

## Security Considerations

**Freezing is permanent.** Calling `freeze-design` is irreversible on-chain. Verify the design is in its final state before invoking this function.

**Content hashes are off-chain references.** The contract records a SHA-256 hash but does not store the files themselves. If the referenced off-chain storage (e.g., IPFS) becomes unavailable, the hash remains as proof of existence but the files cannot be recovered from the chain. Pin content to a reliable storage provider before committing a revision.

**Owner index is append-only.** The `owner-designs` index is not pruned on transfer. The previous owner's index entry still points to the design ID. Consumers of `get-owner-design-at` should cross-reference `get-design` to confirm current ownership.

**Two-step transfers prevent accidents.** Never call `propose-transfer` with an address you do not control. There is no timeout on pending requests; cancel with `cancel-transfer` if the intended recipient cannot accept.

**Collaborator write scope.** Collaborators can commit revisions and update metadata but cannot freeze, change the license, manage other collaborators, or transfer ownership. Audit the collaborator list regularly using `get-collaborator-info`.

**No STX value transferred.** This contract does not handle STX or token transfers. All state changes are metadata operations only.

---

## License

This repository is released under the MIT License. The `LICENSE-*` constants inside the Silicon contract govern the intellectual property terms declared for each individual hardware design entry and are independent of this repository's software license.