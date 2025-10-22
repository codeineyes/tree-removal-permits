;; title: tree-permit-manager
;; version: 1.0.0
;; summary: Tree removal permit system with preservation compliance and environmental impact assessment
;; description: Manages tree removal permits, environmental impact assessment, and preservation ordinance compliance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-high-impact (err u105))

;; Status constants
(define-constant status-pending u1)
(define-constant status-approved u2)
(define-constant status-denied u3)
(define-constant status-completed u4)

;; Impact level constants
(define-constant impact-low u1)
(define-constant impact-medium u2)
(define-constant impact-high u3)

;; Data Variables
(define-data-var permit-counter uint u0)
(define-data-var assessment-counter uint u0)

;; Data Maps
(define-map permits
    { permit-id: (string-ascii 50) }
    {
        applicant: principal,
        property-address: (string-utf8 200),
        tree-species: (string-utf8 100),
        tree-age: uint,
        removal-reason: (string-utf8 500),
        submitted-at: uint,
        status: uint,
        reviewed-by: (optional principal),
        reviewed-at: (optional uint)
    }
)

(define-map impact-assessments
    { permit-id: (string-ascii 50) }
    {
        impact-level: uint,
        canopy-loss: uint,
        replacement-required: bool,
        replacement-count: uint,
        assessed-by: principal,
        assessed-at: uint,
        notes: (string-utf8 500)
    }
)

(define-map authorized-officials
    { official: principal }
    { authorized: bool, added-at: uint }
)

(define-map permit-completions
    { permit-id: (string-ascii 50) }
    {
        completed-at: uint,
        verified-by: principal,
        replacement-planted: bool
    }
)

;; Private Functions
(define-private (is-contract-owner)
    (is-eq tx-sender contract-owner)
)

(define-private (is-authorized-official (official principal))
    (default-to false (get authorized (map-get? authorized-officials { official: official })))
)

(define-private (calculate-impact-level (tree-age uint) (canopy-loss uint))
    (if (or (>= tree-age u50) (>= canopy-loss u75))
        impact-high
        (if (or (>= tree-age u25) (>= canopy-loss u40))
            impact-medium
            impact-low
        )
    )
)

;; Public Functions
(define-public (apply-permit
    (permit-id (string-ascii 50))
    (property-address (string-utf8 200))
    (tree-species (string-utf8 100))
    (tree-age uint)
    (removal-reason (string-utf8 500)))
    (begin
        (asserts! (is-none (map-get? permits { permit-id: permit-id })) err-already-exists)
        (map-set permits
            { permit-id: permit-id }
            {
                applicant: tx-sender,
                property-address: property-address,
                tree-species: tree-species,
                tree-age: tree-age,
                removal-reason: removal-reason,
                submitted-at: block-height,
                status: status-pending,
                reviewed-by: none,
                reviewed-at: none
            }
        )
        (var-set permit-counter (+ (var-get permit-counter) u1))
        (ok true)
    )
)

(define-public (assess-impact
    (permit-id (string-ascii 50))
    (canopy-loss uint)
    (replacement-required bool)
    (replacement-count uint)
    (notes (string-utf8 500)))
    (let (
        (permit (unwrap! (map-get? permits { permit-id: permit-id }) err-not-found))
        (impact-level (calculate-impact-level (get tree-age permit) canopy-loss))
    )
        (asserts! (is-authorized-official tx-sender) err-unauthorized)
        (map-set impact-assessments
            { permit-id: permit-id }
            {
                impact-level: impact-level,
                canopy-loss: canopy-loss,
                replacement-required: replacement-required,
                replacement-count: replacement-count,
                assessed-by: tx-sender,
                assessed-at: block-height,
                notes: notes
            }
        )
        (var-set assessment-counter (+ (var-get assessment-counter) u1))
        (ok impact-level)
    )
)

(define-public (approve-permit (permit-id (string-ascii 50)))
    (let (
        (permit (unwrap! (map-get? permits { permit-id: permit-id }) err-not-found))
        (assessment (map-get? impact-assessments { permit-id: permit-id }))
    )
        (asserts! (is-authorized-official tx-sender) err-unauthorized)
        (asserts! (is-some assessment) err-not-found)
        (asserts! (< (get impact-level (unwrap-panic assessment)) impact-high) err-high-impact)
        (map-set permits
            { permit-id: permit-id }
            (merge permit {
                status: status-approved,
                reviewed-by: (some tx-sender),
                reviewed-at: (some block-height)
            })
        )
        (ok true)
    )
)

(define-public (deny-permit (permit-id (string-ascii 50)))
    (let ((permit (unwrap! (map-get? permits { permit-id: permit-id }) err-not-found)))
        (asserts! (is-authorized-official tx-sender) err-unauthorized)
        (map-set permits
            { permit-id: permit-id }
            (merge permit {
                status: status-denied,
                reviewed-by: (some tx-sender),
                reviewed-at: (some block-height)
            })
        )
        (ok true)
    )
)

(define-public (complete-removal
    (permit-id (string-ascii 50))
    (replacement-planted bool))
    (let ((permit (unwrap! (map-get? permits { permit-id: permit-id }) err-not-found)))
        (asserts! (is-authorized-official tx-sender) err-unauthorized)
        (asserts! (is-eq (get status permit) status-approved) err-invalid-status)
        (map-set permits
            { permit-id: permit-id }
            (merge permit { status: status-completed })
        )
        (map-set permit-completions
            { permit-id: permit-id }
            {
                completed-at: block-height,
                verified-by: tx-sender,
                replacement-planted: replacement-planted
            }
        )
        (ok true)
    )
)

(define-public (authorize-official (official principal))
    (begin
        (asserts! (is-contract-owner) err-owner-only)
        (map-set authorized-officials
            { official: official }
            { authorized: true, added-at: block-height }
        )
        (ok true)
    )
)

(define-public (revoke-official (official principal))
    (begin
        (asserts! (is-contract-owner) err-owner-only)
        (map-set authorized-officials
            { official: official }
            { authorized: false, added-at: block-height }
        )
        (ok true)
    )
)

;; Read-Only Functions
(define-read-only (get-permit-info (permit-id (string-ascii 50)))
    (ok (unwrap! (map-get? permits { permit-id: permit-id }) err-not-found))
)

(define-read-only (get-impact-assessment (permit-id (string-ascii 50)))
    (ok (unwrap! (map-get? impact-assessments { permit-id: permit-id }) err-not-found))
)

(define-read-only (get-completion-info (permit-id (string-ascii 50)))
    (ok (unwrap! (map-get? permit-completions { permit-id: permit-id }) err-not-found))
)

(define-read-only (is-official-authorized (official principal))
    (ok (is-authorized-official official))
)

(define-read-only (get-total-permits)
    (ok (var-get permit-counter))
)

(define-read-only (get-total-assessments)
    (ok (var-get assessment-counter))
)

