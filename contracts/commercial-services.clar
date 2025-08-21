;; Commercial Services Contract
;; Manages commercial drone operations and service delivery

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u500))
(define-constant ERR-SERVICE-NOT-FOUND (err u501))
(define-constant ERR-INVALID-INPUT (err u502))
(define-constant ERR-INSUFFICIENT-PAYMENT (err u503))
(define-constant ERR-SERVICE-COMPLETED (err u504))

;; Data Variables
(define-data-var next-service-id uint u1)
(define-data-var next-provider-id uint u1)
(define-data-var platform-commission uint u5) ;; 5% commission

;; Data Maps
(define-map service-providers
  { provider-id: uint }
  {
    provider-address: principal,
    company-name: (string-ascii 100),
    service-types: (string-ascii 200),
    rating: uint,
    total-jobs: uint,
    active: bool,
    registration-date: uint
  }
)

(define-map service-contracts
  { service-id: uint }
  {
    provider-id: uint,
    client-address: principal,
    service-type: (string-ascii 50),
    description: (string-ascii 300),
    location: (string-ascii 100),
    payment-amount: uint,
    start-date: uint,
    completion-date: uint,
    status: (string-ascii 20),
    data-delivered: bool
  }
)

(define-map service-payments
  { service-id: uint }
  {
    total-amount: uint,
    platform-fee: uint,
    provider-amount: uint,
    escrow-released: bool,
    payment-date: uint
  }
)

(define-map data-collection-jobs
  { job-id: uint }
  {
    service-id: uint,
    data-type: (string-ascii 50),
    collection-area: (string-ascii 100),
    data-format: (string-ascii 30),
    file-hash: (string-ascii 64),
    collection-date: uint,
    verified: bool
  }
)

(define-map service-ratings
  { service-id: uint }
  {
    rating: uint,
    review: (string-ascii 300),
    rating-date: uint
  }
)

;; Public Functions

;; Register service provider
(define-public (register-service-provider
  (company-name (string-ascii 100))
  (service-types (string-ascii 200)))
  (let ((provider-id (var-get next-provider-id)))
    (asserts! (> (len company-name) u0) ERR-INVALID-INPUT)
    (asserts! (> (len service-types) u0) ERR-INVALID-INPUT)

    (map-set service-providers
      { provider-id: provider-id }
      {
        provider-address: tx-sender,
        company-name: company-name,
        service-types: service-types,
        rating: u5,
        total-jobs: u0,
        active: true,
        registration-date: block-height
      }
    )

    (var-set next-provider-id (+ provider-id u1))
    (ok provider-id)
  )
)

;; Create service contract
(define-public (create-service-contract
  (provider-id uint)
  (service-type (string-ascii 50))
  (description (string-ascii 300))
  (location (string-ascii 100))
  (payment-amount uint)
  (start-date uint))
  (let ((service-id (var-get next-service-id))
        (provider (unwrap! (map-get? service-providers { provider-id: provider-id }) ERR-SERVICE-NOT-FOUND)))
    (asserts! (get active provider) ERR-NOT-AUTHORIZED)
    (asserts! (> payment-amount u0) ERR-INVALID-INPUT)
    (asserts! (> start-date block-height) ERR-INVALID-INPUT)

    (map-set service-contracts
      { service-id: service-id }
      {
        provider-id: provider-id,
        client-address: tx-sender,
        service-type: service-type,
        description: description,
        location: location,
        payment-amount: payment-amount,
        start-date: start-date,
        completion-date: u0,
        status: "pending",
        data-delivered: false
      }
    )

    (var-set next-service-id (+ service-id u1))
    (ok service-id)
  )
)

;; Process payment
(define-public (process-payment (service-id uint) (payment-amount uint))
  (let ((service (unwrap! (map-get? service-contracts { service-id: service-id }) ERR-SERVICE-NOT-FOUND)))
    (asserts! (is-eq (get client-address service) tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (>= payment-amount (get payment-amount service)) ERR-INSUFFICIENT-PAYMENT)

    (let ((platform-fee (/ (* payment-amount (var-get platform-commission)) u100))
          (provider-amount (- payment-amount platform-fee)))

      (map-set service-payments
        { service-id: service-id }
        {
          total-amount: payment-amount,
          platform-fee: platform-fee,
          provider-amount: provider-amount,
          escrow-released: false,
          payment-date: block-height
        }
      )

      (map-set service-contracts
        { service-id: service-id }
        (merge service { status: "paid" })
      )
      (ok true)
    )
  )
)

;; Complete service
(define-public (complete-service (service-id uint))
  (let ((service (unwrap! (map-get? service-contracts { service-id: service-id }) ERR-SERVICE-NOT-FOUND))
        (provider (unwrap! (map-get? service-providers { provider-id: (get provider-id service) }) ERR-SERVICE-NOT-FOUND)))
    (asserts! (is-eq (get provider-address provider) tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status service) "paid") ERR-INVALID-INPUT)

    (map-set service-contracts
      { service-id: service-id }
      (merge service {
        status: "completed",
        completion-date: block-height
      })
    )

    (map-set service-providers
      { provider-id: (get provider-id service) }
      (merge provider { total-jobs: (+ (get total-jobs provider) u1) })
    )
    (ok true)
  )
)

;; Submit data collection
(define-public (submit-data-collection
  (job-id uint)
  (service-id uint)
  (data-type (string-ascii 50))
  (collection-area (string-ascii 100))
  (data-format (string-ascii 30))
  (file-hash (string-ascii 64)))
  (let ((service (unwrap! (map-get? service-contracts { service-id: service-id }) ERR-SERVICE-NOT-FOUND)))
    (asserts! (> (len file-hash) u0) ERR-INVALID-INPUT)

    (map-set data-collection-jobs
      { job-id: job-id }
      {
        service-id: service-id,
        data-type: data-type,
        collection-area: collection-area,
        data-format: data-format,
        file-hash: file-hash,
        collection-date: block-height,
        verified: false
      }
    )

    (map-set service-contracts
      { service-id: service-id }
      (merge service { data-delivered: true })
    )
    (ok true)
  )
)

;; Rate service
(define-public (rate-service
  (service-id uint)
  (rating uint)
  (review (string-ascii 300)))
  (let ((service (unwrap! (map-get? service-contracts { service-id: service-id }) ERR-SERVICE-NOT-FOUND)))
    (asserts! (is-eq (get client-address service) tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status service) "completed") ERR-INVALID-INPUT)
    (asserts! (and (>= rating u1) (<= rating u5)) ERR-INVALID-INPUT)

    (map-set service-ratings
      { service-id: service-id }
      {
        rating: rating,
        review: review,
        rating-date: block-height
      }
    )

    (update-provider-rating (get provider-id service) rating)
    (ok true)
  )
)

;; Private Functions

;; Update provider rating
(define-private (update-provider-rating (provider-id uint) (new-rating uint))
  (let ((provider (unwrap-panic (map-get? service-providers { provider-id: provider-id }))))
    (let ((current-rating (get rating provider))
          (total-jobs (get total-jobs provider)))
      (let ((updated-rating (if (> total-jobs u1)
                               (/ (+ (* current-rating (- total-jobs u1)) new-rating) total-jobs)
                               new-rating)))
        (map-set service-providers
          { provider-id: provider-id }
          (merge provider { rating: updated-rating })
        )
      )
    )
    true
  )
)

;; Read-only Functions

;; Get service provider
(define-read-only (get-service-provider (provider-id uint))
  (map-get? service-providers { provider-id: provider-id })
)

;; Get service contract
(define-read-only (get-service-contract (service-id uint))
  (map-get? service-contracts { service-id: service-id })
)

;; Get service payment
(define-read-only (get-service-payment (service-id uint))
  (map-get? service-payments { service-id: service-id })
)

;; Get data collection job
(define-read-only (get-data-collection-job (job-id uint))
  (map-get? data-collection-jobs { job-id: job-id })
)

;; Get service rating
(define-read-only (get-service-rating (service-id uint))
  (map-get? service-ratings { service-id: service-id })
)

;; Calculate total revenue
(define-read-only (calculate-total-revenue (provider-id uint))
  ;; This would require iterating through all services for the provider
  ;; For simplicity, returning a placeholder
  u0
)
