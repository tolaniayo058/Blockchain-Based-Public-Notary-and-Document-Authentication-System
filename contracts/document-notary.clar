;; Document Notarization and Verification Contract
;; Provides secure, tamper-proof notarization services

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-DOCUMENT-EXISTS (err u101))
(define-constant ERR-DOCUMENT-NOT-FOUND (err u102))
(define-constant ERR-INVALID-INPUT (err u103))
(define-constant ERR-INSUFFICIENT-PAYMENT (err u104))

;; Data Variables
(define-data-var document-counter uint u0)
(define-data-var notarization-fee uint u1000000) ;; 1 STX in microSTX
(define-data-var contract-active bool true)

;; Data Maps
(define-map documents
  { document-id: uint }
  {
    document-hash: (buff 32),
    title: (string-ascii 100),
    document-type: (string-ascii 50),
    notary: principal,
    timestamp: uint,
    block-height: uint,
    status: (string-ascii 20)
  }
)

(define-map document-hash-to-id
  { document-hash: (buff 32) }
  { document-id: uint }
)

(define-map authorized-notaries
  { notary: principal }
  { authorized: bool, name: (string-ascii 100) }
)

;; Authorization Functions
(define-public (add-authorized-notary (notary principal) (name (string-ascii 100)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (ok (map-set authorized-notaries { notary: notary } { authorized: true, name: name }))
  )
)

(define-public (remove-authorized-notary (notary principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (ok (map-delete authorized-notaries { notary: notary }))
  )
)

;; Core Notarization Functions
(define-public (notarize-document
  (document-hash (buff 32))
  (title (string-ascii 100))
  (document-type (string-ascii 50)))
  (let
    (
      (document-id (+ (var-get document-counter) u1))
      (notary-info (map-get? authorized-notaries { notary: tx-sender }))
    )
    (asserts! (var-get contract-active) ERR-NOT-AUTHORIZED)
    (asserts! (is-some notary-info) ERR-NOT-AUTHORIZED)
    (asserts! (> (len document-hash) u0) ERR-INVALID-INPUT)
    (asserts! (> (len title) u0) ERR-INVALID-INPUT)
    (asserts! (is-none (map-get? document-hash-to-id { document-hash: document-hash })) ERR-DOCUMENT-EXISTS)

    ;; Store document record
    (map-set documents
      { document-id: document-id }
      {
        document-hash: document-hash,
        title: title,
        document-type: document-type,
        notary: tx-sender,
        timestamp: block-height,
        block-height: block-height,
        status: "notarized"
      }
    )

    ;; Create hash-to-id mapping
    (map-set document-hash-to-id
      { document-hash: document-hash }
      { document-id: document-id }
    )

    ;; Update counter
    (var-set document-counter document-id)

    (ok document-id)
  )
)

(define-public (verify-document (document-hash (buff 32)))
  (let
    (
      (hash-mapping (map-get? document-hash-to-id { document-hash: document-hash }))
    )
    (match hash-mapping
      mapping (let
        (
          (document-id (get document-id mapping))
          (document-info (map-get? documents { document-id: document-id }))
        )
        (match document-info
          info (ok {
            document-id: document-id,
            verified: true,
            notary: (get notary info),
            timestamp: (get timestamp info),
            title: (get title info),
            document-type: (get document-type info),
            status: (get status info)
          })
          (err ERR-DOCUMENT-NOT-FOUND)
        )
      )
      (err ERR-DOCUMENT-NOT-FOUND)
    )
  )
)

(define-public (update-document-status (document-id uint) (new-status (string-ascii 20)))
  (let
    (
      (document-info (map-get? documents { document-id: document-id }))
    )
    (asserts! (is-some document-info) ERR-DOCUMENT-NOT-FOUND)
    (asserts! (or (is-eq tx-sender CONTRACT-OWNER)
                  (is-eq tx-sender (get notary (unwrap-panic document-info)))) ERR-NOT-AUTHORIZED)

    (map-set documents
      { document-id: document-id }
      (merge (unwrap-panic document-info) { status: new-status })
    )

    (ok true)
  )
)

;; Administrative Functions
(define-public (set-notarization-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> new-fee u0) ERR-INVALID-INPUT)
    (var-set notarization-fee new-fee)
    (ok true)
  )
)

(define-public (toggle-contract-status)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set contract-active (not (var-get contract-active)))
    (ok (var-get contract-active))
  )
)

;; Read-Only Functions
(define-read-only (get-document-info (document-id uint))
  (map-get? documents { document-id: document-id })
)

(define-read-only (get-document-by-hash (document-hash (buff 32)))
  (let
    (
      (hash-mapping (map-get? document-hash-to-id { document-hash: document-hash }))
    )
    (match hash-mapping
      mapping (map-get? documents { document-id: (get document-id mapping) })
      none
    )
  )
)

(define-read-only (is-authorized-notary (notary principal))
  (default-to false (get authorized (map-get? authorized-notaries { notary: notary })))
)

(define-read-only (get-notarization-fee)
  (var-get notarization-fee)
)

(define-read-only (get-document-count)
  (var-get document-counter)
)

(define-read-only (is-contract-active)
  (var-get contract-active)
)
