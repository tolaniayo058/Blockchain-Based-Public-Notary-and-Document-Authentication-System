;; Business Incorporation Filing Contract
;; Processes new business registrations and corporate filings

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u400))
(define-constant ERR-BUSINESS-EXISTS (err u401))
(define-constant ERR-BUSINESS-NOT-FOUND (err u402))
(define-constant ERR-INVALID-INPUT (err u403))
(define-constant ERR-INVALID-BUSINESS-TYPE (err u404))

;; Data Variables
(define-data-var business-counter uint u0)
(define-data-var filing-fee uint u10000000) ;; 10 STX in microSTX

;; Data Maps
(define-map business-registrations
  { business-id: uint }
  {
    business-name: (string-ascii 100),
    business-type: (string-ascii 19),
    registration-date: uint,
    owner-principal: principal,
    business-address: (string-ascii 200),
    jurisdiction: (string-ascii 50),
    status: (string-ascii 20),
    ein: (optional (string-ascii 20)),
    registration-hash: (buff 32)
  }
)

(define-map business-name-registry
  { name-hash: (buff 32) }
  { business-id: uint, reserved: bool }
)

(define-map authorized-registrars
  { registrar: principal }
  {
    authorized: bool,
    organization: (string-ascii 100),
    jurisdiction: (string-ascii 50)
  }
)

(define-map business-filings
  { filing-id: uint }
  {
    business-id: uint,
    filing-type: (string-ascii 50),
    filing-date: uint,
    filing-data: (string-ascii 500),
    filed-by: principal,
    status: (string-ascii 20)
  }
)

(define-data-var filing-counter uint u0)

;; Valid business types
(define-constant VALID-BUSINESS-TYPES (list
  "LLC"
  "Corporation"
  "Partnership"
  "Sole Proprietorship"
  "Non-Profit"
))

;; Authorization Functions
(define-public (add-authorized-registrar
  (registrar principal)
  (organization (string-ascii 100))
  (jurisdiction (string-ascii 50)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (ok (map-set authorized-registrars
      { registrar: registrar }
      {
        authorized: true,
        organization: organization,
        jurisdiction: jurisdiction
      }))
  )
)

;; Business Registration Functions
(define-public (register-business
  (business-name (string-ascii 100))
  (business-type (string-ascii 19))
  (business-address (string-ascii 200))
  (jurisdiction (string-ascii 50)))
  (let
    (
      (business-id (+ (var-get business-counter) u1))
      (name-hash (sha256 (unwrap-panic (to-consensus-buff? business-name))))
      (registrar-info (map-get? authorized-registrars { registrar: tx-sender }))
      (registration-hash (sha256 (concat (concat (unwrap-panic (to-consensus-buff? business-name))
                                                (unwrap-panic (to-consensus-buff? business-type)))
                                        (unwrap-panic (to-consensus-buff? business-id)))))
    )
    (asserts! (is-some registrar-info) ERR-NOT-AUTHORIZED)
    (asserts! (> (len business-name) u0) ERR-INVALID-INPUT)
    (asserts! (> (len business-address) u0) ERR-INVALID-INPUT)
    (asserts! (is-some (index-of VALID-BUSINESS-TYPES business-type)) ERR-INVALID-BUSINESS-TYPE)
    (asserts! (is-none (map-get? business-name-registry { name-hash: name-hash })) ERR-BUSINESS-EXISTS)

    ;; Register business name
    (map-set business-name-registry
      { name-hash: name-hash }
      { business-id: business-id, reserved: false }
    )

    ;; Store business registration
    (map-set business-registrations
      { business-id: business-id }
      {
        business-name: business-name,
        business-type: business-type,
        registration-date: block-height,
        owner-principal: tx-sender,
        business-address: business-address,
        jurisdiction: jurisdiction,
        status: "pending",
        ein: none,
        registration-hash: registration-hash
      }
    )

    ;; Update counter
    (var-set business-counter business-id)

    (ok business-id)
  )
)

(define-public (approve-business-registration (business-id uint) (ein (string-ascii 20)))
  (let
    (
      (business-info (map-get? business-registrations { business-id: business-id }))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-some business-info) ERR-BUSINESS-NOT-FOUND)
    (asserts! (is-eq (get status (unwrap-panic business-info)) "pending") ERR-INVALID-INPUT)
    (asserts! (> (len ein) u0) ERR-INVALID-INPUT)

    (map-set business-registrations
      { business-id: business-id }
      (merge (unwrap-panic business-info) {
        status: "active",
        ein: (some ein)
      })
    )

    (ok true)
  )
)

;; Business Filing Functions
(define-public (file-business-document
  (business-id uint)
  (filing-type (string-ascii 50))
  (filing-data (string-ascii 500)))
  (let
    (
      (filing-id (+ (var-get filing-counter) u1))
      (business-info (map-get? business-registrations { business-id: business-id }))
    )
    (asserts! (is-some business-info) ERR-BUSINESS-NOT-FOUND)
    (asserts! (or (is-eq tx-sender (get owner-principal (unwrap-panic business-info)))
                  (is-eq tx-sender CONTRACT-OWNER)) ERR-NOT-AUTHORIZED)
    (asserts! (> (len filing-type) u0) ERR-INVALID-INPUT)

    (map-set business-filings
      { filing-id: filing-id }
      {
        business-id: business-id,
        filing-type: filing-type,
        filing-date: block-height,
        filing-data: filing-data,
        filed-by: tx-sender,
        status: "submitted"
      }
    )

    (var-set filing-counter filing-id)

    (ok filing-id)
  )
)

;; Verification Functions
(define-public (verify-business-registration (business-id uint))
  (let
    (
      (business-info (map-get? business-registrations { business-id: business-id }))
    )
    (match business-info
      info (ok {
        business-id: business-id,
        verified: true,
        business-name: (get business-name info),
        business-type: (get business-type info),
        registration-date: (get registration-date info),
        owner-principal: (get owner-principal info),
        business-address: (get business-address info),
        jurisdiction: (get jurisdiction info),
        status: (get status info),
        ein: (get ein info)
      })
      (err ERR-BUSINESS-NOT-FOUND)
    )
  )
)

(define-public (check-business-name-availability (business-name (string-ascii 100)))
  (let
    (
      (name-hash (sha256 (unwrap-panic (to-consensus-buff? business-name))))
      (name-info (map-get? business-name-registry { name-hash: name-hash }))
    )
    (ok {
      available: (is-none name-info),
      reserved: (if (is-some name-info) (get reserved (unwrap-panic name-info)) false)
    })
  )
)

;; Administrative Functions
(define-public (update-business-status (business-id uint) (new-status (string-ascii 20)))
  (let
    (
      (business-info (map-get? business-registrations { business-id: business-id }))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (is-some business-info) ERR-BUSINESS-NOT-FOUND)

    (map-set business-registrations
      { business-id: business-id }
      (merge (unwrap-panic business-info) { status: new-status })
    )

    (ok true)
  )
)

(define-public (set-filing-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> new-fee u0) ERR-INVALID-INPUT)
    (var-set filing-fee new-fee)
    (ok true)
  )
)

;; Read-Only Functions
(define-read-only (get-business-registration (business-id uint))
  (map-get? business-registrations { business-id: business-id })
)

(define-read-only (get-business-filing (filing-id uint))
  (map-get? business-filings { filing-id: filing-id })
)

(define-read-only (is-authorized-registrar (registrar principal))
  (default-to false (get authorized (map-get? authorized-registrars { registrar: registrar })))
)

(define-read-only (get-business-count)
  (var-get business-counter)
)

(define-read-only (get-filing-count)
  (var-get filing-counter)
)

(define-read-only (get-filing-fee)
  (var-get filing-fee)
)

(define-read-only (get-valid-business-types)
  VALID-BUSINESS-TYPES
)
