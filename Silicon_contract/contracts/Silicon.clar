;; Silicon - Hardware Design IP Registry
;; PCB layouts, chip architectures, and component configurations
;; with revision-level tracking on the Stacks blockchain.

;; ============================================================
;; Constants
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-DESIGN-NOT-FOUND     (err u101))
(define-constant ERR-REVISION-NOT-FOUND   (err u102))
(define-constant ERR-ALREADY-EXISTS       (err u103))
(define-constant ERR-INVALID-PARAMS       (err u104))
(define-constant ERR-NOT-OWNER            (err u105))
(define-constant ERR-FROZEN               (err u106))
(define-constant ERR-INVALID-STATUS       (err u107))
(define-constant ERR-TRANSFER-DENIED      (err u108))
(define-constant ERR-COLLABORATOR-EXISTS  (err u109))
(define-constant ERR-COLLABORATOR-MISSING (err u110))

;; Design categories
(define-constant CATEGORY-PCB       u1)
(define-constant CATEGORY-CHIP      u2)
(define-constant CATEGORY-COMPONENT u3)
(define-constant CATEGORY-SYSTEM    u4)

;; Revision statuses
(define-constant STATUS-DRAFT      u1)
(define-constant STATUS-REVIEW     u2)
(define-constant STATUS-APPROVED   u3)
(define-constant STATUS-DEPRECATED u4)

;; License types
(define-constant LICENSE-PROPRIETARY u1)
(define-constant LICENSE-OPEN        u2)
(define-constant LICENSE-RESTRICTED  u3)

;; ============================================================
;; Data Variables
;; ============================================================

(define-data-var next-design-id uint u1)
(define-data-var total-designs   uint u0)
(define-data-var total-revisions uint u0)

;; ============================================================
;; Data Maps
;; ============================================================

;; Core design record
(define-map designs
  { design-id: uint }
  {
    owner:           principal,
    name:            (string-ascii 128),
    description:     (string-ascii 512),
    category:        uint,
    license-type:    uint,
    is-frozen:       bool,
    latest-revision: uint,
    revision-count:  uint,
    created-at:      uint,
    updated-at:      uint,
    tags:            (string-ascii 256)
  }
)

;; Revision record keyed by design-id + revision-number
(define-map revisions
  { design-id: uint, revision: uint }
  {
    author:          principal,
    revision-number: uint,
    title:           (string-ascii 128),
    notes:           (string-ascii 512),
    ;; Content hash (SHA-256 of design files, stored off-chain / IPFS)
    content-hash:    (buff 32),
    ;; Optional parent revision for branch tracking (0 = no parent)
    parent-revision: uint,
    status:          uint,
    created-at:      uint,
    file-count:      uint,
    checksum:        (string-ascii 64)
  }
)

;; Approved collaborators per design
(define-map collaborators
  { design-id: uint, collaborator: principal }
  { added-at: uint, added-by: principal }
)

;; Lookup: owner -> list of design IDs (index map)
(define-map owner-designs
  { owner: principal, index: uint }
  { design-id: uint }
)

(define-map owner-design-count
  { owner: principal }
  { count: uint }
)

;; Transfer requests awaiting acceptance
(define-map transfer-requests
  { design-id: uint }
  { proposed-owner: principal, requested-at: uint }
)

;; Revision annotations (comments/QA notes on a specific revision)
(define-map revision-annotations
  { design-id: uint, revision: uint, annotation-id: uint }
  {
    author:     principal,
    note:       (string-ascii 512),
    created-at: uint
  }
)

(define-map revision-annotation-count
  { design-id: uint, revision: uint }
  { count: uint }
)

;; ============================================================
;; Private Helpers
;; ============================================================

(define-private (is-design-owner (design-id uint) (caller principal))
  (match (map-get? designs { design-id: design-id })
    design (is-eq (get owner design) caller)
    false
  )
)

(define-private (is-collaborator (design-id uint) (caller principal))
  (is-some (map-get? collaborators { design-id: design-id, collaborator: caller }))
)

(define-private (can-write (design-id uint) (caller principal))
  (or
    (is-design-owner design-id caller)
    (is-collaborator design-id caller)
  )
)

(define-private (valid-category (cat uint))
  (or
    (is-eq cat CATEGORY-PCB)
    (or
      (is-eq cat CATEGORY-CHIP)
      (or (is-eq cat CATEGORY-COMPONENT) (is-eq cat CATEGORY-SYSTEM))
    )
  )
)

(define-private (valid-license (lic uint))
  (or
    (is-eq lic LICENSE-PROPRIETARY)
    (or (is-eq lic LICENSE-OPEN) (is-eq lic LICENSE-RESTRICTED))
  )
)

(define-private (valid-status (s uint))
  (or
    (is-eq s STATUS-DRAFT)
    (or
      (is-eq s STATUS-REVIEW)
      (or (is-eq s STATUS-APPROVED) (is-eq s STATUS-DEPRECATED))
    )
  )
)

;; ============================================================
;; Design Management
;; ============================================================

;; Register a new hardware design IP entry
(define-public (register-design
    (name         (string-ascii 128))
    (description  (string-ascii 512))
    (category     uint)
    (license-type uint)
    (tags         (string-ascii 256))
  )
  (let
    (
      (design-id (var-get next-design-id))
      (now       stacks-block-height)
      (owner-count
        (default-to { count: u0 }
          (map-get? owner-design-count { owner: tx-sender })))
    )
    (asserts! (valid-category category)    ERR-INVALID-PARAMS)
    (asserts! (valid-license license-type) ERR-INVALID-PARAMS)
    (asserts! (> (len name) u0)            ERR-INVALID-PARAMS)

    ;; Store the design
    (map-set designs { design-id: design-id }
      {
        owner:           tx-sender,
        name:            name,
        description:     description,
        category:        category,
        license-type:    license-type,
        is-frozen:       false,
        latest-revision: u0,
        revision-count:  u0,
        created-at:      now,
        updated-at:      now,
        tags:            tags
      }
    )

    ;; Index design under owner
    (map-set owner-designs
      { owner: tx-sender, index: (get count owner-count) }
      { design-id: design-id }
    )
    (map-set owner-design-count { owner: tx-sender }
      { count: (+ (get count owner-count) u1) }
    )

    ;; Advance global counters
    (var-set next-design-id (+ design-id u1))
    (var-set total-designs  (+ (var-get total-designs) u1))

    (ok design-id)
  )
)

;; Update top-level design metadata (owner or collaborator)
(define-public (update-design-metadata
    (design-id   uint)
    (description (string-ascii 512))
    (tags        (string-ascii 256))
  )
  (let ((design (unwrap! (map-get? designs { design-id: design-id }) ERR-DESIGN-NOT-FOUND)))
    (asserts! (can-write design-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (not (get is-frozen design))    ERR-FROZEN)

    (map-set designs { design-id: design-id }
      (merge design {
        description: description,
        tags:        tags,
        updated-at:  stacks-block-height
      })
    )
    (ok true)
  )
)

;; Change the license type (owner only)
(define-public (set-license
    (design-id    uint)
    (license-type uint)
  )
  (let ((design (unwrap! (map-get? designs { design-id: design-id }) ERR-DESIGN-NOT-FOUND)))
    (asserts! (is-design-owner design-id tx-sender) ERR-NOT-OWNER)
    (asserts! (not (get is-frozen design))          ERR-FROZEN)
    (asserts! (valid-license license-type)          ERR-INVALID-PARAMS)

    (map-set designs { design-id: design-id }
      (merge design {
        license-type: license-type,
        updated-at:   stacks-block-height
      })
    )
    (ok true)
  )
)

;; Freeze a design so no further changes are allowed (owner only, irreversible)
(define-public (freeze-design (design-id uint))
  (let ((design (unwrap! (map-get? designs { design-id: design-id }) ERR-DESIGN-NOT-FOUND)))
    (asserts! (is-design-owner design-id tx-sender) ERR-NOT-OWNER)
    (asserts! (not (get is-frozen design))          ERR-FROZEN)

    (map-set designs { design-id: design-id }
      (merge design {
        is-frozen:  true,
        updated-at: stacks-block-height
      })
    )
    (ok true)
  )
)

;; ============================================================
;; Ownership Transfer
;; ============================================================

;; Initiate a two-step ownership transfer
(define-public (propose-transfer (design-id uint) (new-owner principal))
  (let ((design (unwrap! (map-get? designs { design-id: design-id }) ERR-DESIGN-NOT-FOUND)))
    (asserts! (is-design-owner design-id tx-sender) ERR-NOT-OWNER)
    (asserts! (not (get is-frozen design))          ERR-FROZEN)
    (asserts! (not (is-eq new-owner tx-sender))     ERR-INVALID-PARAMS)

    (map-set transfer-requests { design-id: design-id }
      { proposed-owner: new-owner, requested-at: stacks-block-height }
    )
    (ok true)
  )
)

;; Accept a pending transfer (must be called by the proposed new owner)
(define-public (accept-transfer (design-id uint))
  (let
    (
      (design   (unwrap! (map-get? designs { design-id: design-id }) ERR-DESIGN-NOT-FOUND))
      (request  (unwrap! (map-get? transfer-requests { design-id: design-id }) ERR-TRANSFER-DENIED))
      (new-owner-count
        (default-to { count: u0 }
          (map-get? owner-design-count { owner: tx-sender })))
    )
    (asserts! (is-eq (get proposed-owner request) tx-sender) ERR-TRANSFER-DENIED)
    (asserts! (not (get is-frozen design))                    ERR-FROZEN)

    ;; Update design owner
    (map-set designs { design-id: design-id }
      (merge design {
        owner:      tx-sender,
        updated-at: stacks-block-height
      })
    )

    ;; Index design under new owner
    (map-set owner-designs
      { owner: tx-sender, index: (get count new-owner-count) }
      { design-id: design-id }
    )
    (map-set owner-design-count { owner: tx-sender }
      { count: (+ (get count new-owner-count) u1) }
    )

    ;; Remove the pending request
    (map-delete transfer-requests { design-id: design-id })

    (ok true)
  )
)

;; Cancel a pending transfer (owner only)
(define-public (cancel-transfer (design-id uint))
  (begin
    (asserts! (is-design-owner design-id tx-sender) ERR-NOT-OWNER)
    (asserts! (is-some (map-get? transfer-requests { design-id: design-id })) ERR-TRANSFER-DENIED)
    (map-delete transfer-requests { design-id: design-id })
    (ok true)
  )
)

;; ============================================================
;; Collaborator Management
;; ============================================================

(define-public (add-collaborator (design-id uint) (collaborator principal))
  (let ((design (unwrap! (map-get? designs { design-id: design-id }) ERR-DESIGN-NOT-FOUND)))
    (asserts! (is-design-owner design-id tx-sender)                         ERR-NOT-OWNER)
    (asserts! (not (get is-frozen design))                                  ERR-FROZEN)
    (asserts! (not (is-eq collaborator (get owner design)))                 ERR-INVALID-PARAMS)
    (asserts! (is-none (map-get? collaborators
                { design-id: design-id, collaborator: collaborator }))      ERR-COLLABORATOR-EXISTS)

    (map-set collaborators
      { design-id: design-id, collaborator: collaborator }
      { added-at: stacks-block-height, added-by: tx-sender }
    )
    (ok true)
  )
)

(define-public (remove-collaborator (design-id uint) (collaborator principal))
  (begin
    (asserts! (is-design-owner design-id tx-sender) ERR-NOT-OWNER)
    (asserts! (is-some (map-get? collaborators
                { design-id: design-id, collaborator: collaborator }))
              ERR-COLLABORATOR-MISSING)

    (map-delete collaborators { design-id: design-id, collaborator: collaborator })
    (ok true)
  )
)

;; ============================================================
;; Revision Management
;; ============================================================

;; Commit a new revision to a design
(define-public (commit-revision
    (design-id       uint)
    (title           (string-ascii 128))
    (notes           (string-ascii 512))
    (content-hash    (buff 32))
    (parent-revision uint)
    (file-count      uint)
    (checksum        (string-ascii 64))
  )
  (let
    (
      (design  (unwrap! (map-get? designs { design-id: design-id }) ERR-DESIGN-NOT-FOUND))
      (new-rev (+ (get revision-count design) u1))
      (now     stacks-block-height)
    )
    (asserts! (can-write design-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (not (get is-frozen design))    ERR-FROZEN)
    (asserts! (> (len title) u0)              ERR-INVALID-PARAMS)
    ;; parent-revision must be 0 (no parent) or a valid existing revision
    (asserts!
      (or
        (is-eq parent-revision u0)
        (is-some (map-get? revisions { design-id: design-id, revision: parent-revision }))
      )
      ERR-REVISION-NOT-FOUND
    )

    (map-set revisions
      { design-id: design-id, revision: new-rev }
      {
        author:          tx-sender,
        revision-number: new-rev,
        title:           title,
        notes:           notes,
        content-hash:    content-hash,
        parent-revision: parent-revision,
        status:          STATUS-DRAFT,
        created-at:      now,
        file-count:      file-count,
        checksum:        checksum
      }
    )

    ;; Update the parent design record
    (map-set designs { design-id: design-id }
      (merge design {
        latest-revision: new-rev,
        revision-count:  new-rev,
        updated-at:      now
      })
    )

    (var-set total-revisions (+ (var-get total-revisions) u1))

    (ok new-rev)
  )
)

;; Advance a revision through its lifecycle status
(define-public (set-revision-status
    (design-id  uint)
    (revision   uint)
    (new-status uint)
  )
  (let
    (
      (design (unwrap! (map-get? designs   { design-id: design-id }) ERR-DESIGN-NOT-FOUND))
      (rev    (unwrap! (map-get? revisions { design-id: design-id, revision: revision }) ERR-REVISION-NOT-FOUND))
    )
    ;; Only owner or the revision author can update status
    (asserts!
      (or
        (is-design-owner design-id tx-sender)
        (is-eq (get author rev) tx-sender)
      )
      ERR-NOT-AUTHORIZED
    )
    (asserts! (not (get is-frozen design)) ERR-FROZEN)
    (asserts! (valid-status new-status)    ERR-INVALID-STATUS)

    (map-set revisions { design-id: design-id, revision: revision }
      (merge rev { status: new-status })
    )
    (ok true)
  )
)

;; ============================================================
;; Revision Annotations
;; ============================================================

(define-public (add-annotation
    (design-id uint)
    (revision  uint)
    (note      (string-ascii 512))
  )
  (let
    (
      (design (unwrap! (map-get? designs   { design-id: design-id }) ERR-DESIGN-NOT-FOUND))
      (rev    (unwrap! (map-get? revisions { design-id: design-id, revision: revision }) ERR-REVISION-NOT-FOUND))
      (ann-count
        (default-to { count: u0 }
          (map-get? revision-annotation-count { design-id: design-id, revision: revision })))
      (ann-id (get count ann-count))
    )
    (asserts! (can-write design-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> (len note) u0)               ERR-INVALID-PARAMS)

    (map-set revision-annotations
      { design-id: design-id, revision: revision, annotation-id: ann-id }
      {
        author:     tx-sender,
        note:       note,
        created-at: stacks-block-height
      }
    )
    (map-set revision-annotation-count
      { design-id: design-id, revision: revision }
      { count: (+ ann-id u1) }
    )
    (ok ann-id)
  )
)

;; ============================================================
;; Read-Only Functions
;; ============================================================

(define-read-only (get-design (design-id uint))
  (map-get? designs { design-id: design-id })
)

(define-read-only (get-revision (design-id uint) (revision uint))
  (map-get? revisions { design-id: design-id, revision: revision })
)

(define-read-only (get-latest-revision (design-id uint))
  (match (map-get? designs { design-id: design-id })
    design
      (map-get? revisions
        { design-id: design-id, revision: (get latest-revision design) })
    none
  )
)

(define-read-only (get-collaborator-info (design-id uint) (collaborator principal))
  (map-get? collaborators { design-id: design-id, collaborator: collaborator })
)

(define-read-only (get-annotation
    (design-id     uint)
    (revision      uint)
    (annotation-id uint)
  )
  (map-get? revision-annotations
    { design-id: design-id, revision: revision, annotation-id: annotation-id })
)

(define-read-only (get-annotation-count (design-id uint) (revision uint))
  (default-to { count: u0 }
    (map-get? revision-annotation-count { design-id: design-id, revision: revision }))
)

(define-read-only (get-transfer-request (design-id uint))
  (map-get? transfer-requests { design-id: design-id })
)

(define-read-only (get-owner-design-count (owner principal))
  (default-to { count: u0 }
    (map-get? owner-design-count { owner: owner }))
)

(define-read-only (get-owner-design-at (owner principal) (index uint))
  (map-get? owner-designs { owner: owner, index: index })
)

(define-read-only (get-total-designs)
  (var-get total-designs)
)

(define-read-only (get-total-revisions)
  (var-get total-revisions)
)

(define-read-only (get-next-design-id)
  (var-get next-design-id)
)

;; Check whether a given principal can write to a design
(define-read-only (can-write-design (design-id uint) (caller principal))
  (can-write design-id caller)
)

;; Return status label as a string for a numeric status code
(define-read-only (status-label (status uint))
  (if (is-eq status STATUS-DRAFT)      "draft"
  (if (is-eq status STATUS-REVIEW)     "review"
  (if (is-eq status STATUS-APPROVED)   "approved"
  (if (is-eq status STATUS-DEPRECATED) "deprecated"
  "unknown"))))
)

;; Return category label for a numeric category code
(define-read-only (category-label (category uint))
  (if (is-eq category CATEGORY-PCB)       "pcb"
  (if (is-eq category CATEGORY-CHIP)      "chip"
  (if (is-eq category CATEGORY-COMPONENT) "component"
  (if (is-eq category CATEGORY-SYSTEM)    "system"
  "unknown"))))
)
