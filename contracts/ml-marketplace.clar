;; ModelNet - On-Chain Machine Learning Marketplace
;; A decentralized platform for trading ML models and datasets

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-OWNER-ONLY (err u100))
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-UNAUTHORIZED (err u102))
(define-constant ERR-INSUFFICIENT-FUNDS (err u103))
(define-constant ERR-ALREADY-EXISTS (err u104))
(define-constant ERR-INVALID-PRICE (err u105))
(define-constant ERR-INVALID-RATING (err u106))
(define-constant ERR-ALREADY-PURCHASED (err u107))
(define-constant ERR-SELF-RATING (err u108))

;; Platform fee (2% = 200 basis points)
(define-constant PLATFORM-FEE-BPS u200)
(define-constant MAX-BPS u10000)

;; Data structures

;; User profile structure
(define-map users principal
  {
    username: (string-ascii 50),
    reputation-score: uint,
    total-earnings: uint,
    models-published: uint,
    datasets-published: uint,
    joined-at: uint
  }
)

;; Model registry
(define-map models uint
  {
    id: uint,
    publisher: principal,
    name: (string-ascii 100),
    description: (string-ascii 500),
    category: (string-ascii 50),
    price: uint,
    total-sales: uint,
    rating-sum: uint,
    rating-count: uint,
    created-at: uint,
    is-active: bool
  }
)

;; Dataset registry
(define-map datasets uint
  {
    id: uint,
    publisher: principal,
    name: (string-ascii 100),
    description: (string-ascii 500),
    category: (string-ascii 50),
    price: uint,
    total-sales: uint,
    rating-sum: uint,
    rating-count: uint,
    created-at: uint,
    is-active: bool
  }
)

;; Access control for purchased models/datasets
(define-map model-access { model-id: uint, buyer: principal } { purchased-at: uint, access-granted: bool })
(define-map dataset-access { dataset-id: uint, buyer: principal } { purchased-at: uint, access-granted: bool })

;; Ratings tracking
(define-map model-ratings { model-id: uint, rater: principal } { rating: uint, rated-at: uint })
(define-map dataset-ratings { dataset-id: uint, rater: principal } { rating: uint, rated-at: uint })

;; Earnings tracking
(define-map user-earnings principal uint)

;; Counter variables
(define-data-var next-model-id uint u1)
(define-data-var next-dataset-id uint u1)
(define-data-var total-platform-fees uint u0)

;; Helper functions

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (calculate-platform-fee (amount uint))
  (/ (* amount PLATFORM-FEE-BPS) MAX-BPS)
)

(define-private (calculate-seller-amount (amount uint))
  (- amount (calculate-platform-fee amount))
)

;; Public functions

;; User registration
(define-public (register-user (username (string-ascii 50)))
  (let ((existing-user (map-get? users tx-sender)))
    (if (is-some existing-user)
        ERR-ALREADY-EXISTS
        (begin
          (map-set users tx-sender
            {
              username: username,
              reputation-score: u0,
              total-earnings: u0,
              models-published: u0,
              datasets-published: u0,
              joined-at: burn-block-height
            }
          )
          (ok true)
        )
    )
  )
)

;; Register a new ML model
(define-public (register-model 
                (name (string-ascii 100)) 
                (description (string-ascii 500)) 
                (category (string-ascii 50)) 
                (price uint))
  (let ((model-id (var-get next-model-id))
        (user (map-get? users tx-sender)))
    (asserts! (is-some user) ERR-NOT-FOUND)
    (asserts! (> price u0) ERR-INVALID-PRICE)
    (begin
      ;; Create model entry
      (map-set models model-id
        {
          id: model-id,
          publisher: tx-sender,
          name: name,
          description: description,
          category: category,
          price: price,
          total-sales: u0,
          rating-sum: u0,
          rating-count: u0,
          created-at: burn-block-height,
          is-active: true
        }
      )
      ;; Update user stats
      (match user some-user
        (map-set users tx-sender
          (merge some-user { models-published: (+ (get models-published some-user) u1) })
        )
        false
      )
      ;; Increment model counter
      (var-set next-model-id (+ model-id u1))
      (ok model-id)
    )
  )
)

;; Register a new dataset
(define-public (register-dataset 
                (name (string-ascii 100)) 
                (description (string-ascii 500)) 
                (category (string-ascii 50)) 
                (price uint))
  (let ((dataset-id (var-get next-dataset-id))
        (user (map-get? users tx-sender)))
    (asserts! (is-some user) ERR-NOT-FOUND)
    (asserts! (> price u0) ERR-INVALID-PRICE)
    (begin
      ;; Create dataset entry
      (map-set datasets dataset-id
        {
          id: dataset-id,
          publisher: tx-sender,
          name: name,
          description: description,
          category: category,
          price: price,
          total-sales: u0,
          rating-sum: u0,
          rating-count: u0,
          created-at: burn-block-height,
          is-active: true
        }
      )
      ;; Update user stats
      (match user some-user
        (map-set users tx-sender
          (merge some-user { datasets-published: (+ (get datasets-published some-user) u1) })
        )
        false
      )
      ;; Increment dataset counter
      (var-set next-dataset-id (+ dataset-id u1))
      (ok dataset-id)
    )
  )
)

;; Purchase model access
(define-public (purchase-model-access (model-id uint))
  (let ((model (unwrap! (map-get? models model-id) ERR-NOT-FOUND))
        (existing-access (map-get? model-access { model-id: model-id, buyer: tx-sender })))
    (asserts! (get is-active model) ERR-NOT-FOUND)
    (asserts! (is-none existing-access) ERR-ALREADY-PURCHASED)
    (asserts! (not (is-eq tx-sender (get publisher model))) ERR-UNAUTHORIZED)
    
    (let ((price (get price model))
          (platform-fee (calculate-platform-fee price))
          (seller-amount (calculate-seller-amount price))
          (publisher (get publisher model)))
      
      ;; Transfer payment
      (try! (stx-transfer? price tx-sender (as-contract tx-sender)))
      
      ;; Transfer to seller
      (try! (as-contract (stx-transfer? seller-amount tx-sender publisher)))
      
      ;; Track platform fees
      (var-set total-platform-fees (+ (var-get total-platform-fees) platform-fee))
      
      ;; Grant access
      (map-set model-access { model-id: model-id, buyer: tx-sender }
        { purchased-at: burn-block-height, access-granted: true }
      )
      
      ;; Update model stats
      (map-set models model-id
        (merge model { total-sales: (+ (get total-sales model) u1) })
      )
      
      ;; Update seller earnings
      (let ((current-earnings (default-to u0 (map-get? user-earnings publisher))))
        (map-set user-earnings publisher (+ current-earnings seller-amount))
      )
      
      (ok true)
    )
  )
)

;; Purchase dataset access
(define-public (purchase-dataset-access (dataset-id uint))
  (let ((dataset (unwrap! (map-get? datasets dataset-id) ERR-NOT-FOUND))
        (existing-access (map-get? dataset-access { dataset-id: dataset-id, buyer: tx-sender })))
    (asserts! (get is-active dataset) ERR-NOT-FOUND)
    (asserts! (is-none existing-access) ERR-ALREADY-PURCHASED)
    (asserts! (not (is-eq tx-sender (get publisher dataset))) ERR-UNAUTHORIZED)
    
    (let ((price (get price dataset))
          (platform-fee (calculate-platform-fee price))
          (seller-amount (calculate-seller-amount price))
          (publisher (get publisher dataset)))
      
      ;; Transfer payment
      (try! (stx-transfer? price tx-sender (as-contract tx-sender)))
      
      ;; Transfer to seller
      (try! (as-contract (stx-transfer? seller-amount tx-sender publisher)))
      
      ;; Track platform fees
      (var-set total-platform-fees (+ (var-get total-platform-fees) platform-fee))
      
      ;; Grant access
      (map-set dataset-access { dataset-id: dataset-id, buyer: tx-sender }
        { purchased-at: burn-block-height, access-granted: true }
      )
      
      ;; Update dataset stats
      (map-set datasets dataset-id
        (merge dataset { total-sales: (+ (get total-sales dataset) u1) })
      )
      
      ;; Update seller earnings
      (let ((current-earnings (default-to u0 (map-get? user-earnings publisher))))
        (map-set user-earnings publisher (+ current-earnings seller-amount))
      )
      
      (ok true)
    )
  )
)

;; Rate a model (1-5 stars)
(define-public (rate-model (model-id uint) (rating uint))
  (let ((model (unwrap! (map-get? models model-id) ERR-NOT-FOUND))
        (access (map-get? model-access { model-id: model-id, buyer: tx-sender }))
        (existing-rating (map-get? model-ratings { model-id: model-id, rater: tx-sender })))
    (asserts! (and (>= rating u1) (<= rating u5)) ERR-INVALID-RATING)
    (asserts! (is-some access) ERR-UNAUTHORIZED)
    (asserts! (not (is-eq tx-sender (get publisher model))) ERR-SELF-RATING)
    
    (if (is-some existing-rating)
        ;; Update existing rating
        (let ((old-rating (get rating (unwrap-panic existing-rating)))
              (new-rating-sum (+ (- (get rating-sum model) old-rating) rating)))
          (map-set model-ratings { model-id: model-id, rater: tx-sender }
            { rating: rating, rated-at: burn-block-height }
          )
          (map-set models model-id
            (merge model { rating-sum: new-rating-sum })
          )
        )
        ;; Add new rating
        (begin
          (map-set model-ratings { model-id: model-id, rater: tx-sender }
            { rating: rating, rated-at: burn-block-height }
          )
          (map-set models model-id
            (merge model {
              rating-sum: (+ (get rating-sum model) rating),
              rating-count: (+ (get rating-count model) u1)
            })
          )
        )
    )
    (ok true)
  )
)

;; Rate a dataset (1-5 stars)
(define-public (rate-dataset (dataset-id uint) (rating uint))
  (let ((dataset (unwrap! (map-get? datasets dataset-id) ERR-NOT-FOUND))
        (access (map-get? dataset-access { dataset-id: dataset-id, buyer: tx-sender }))
        (existing-rating (map-get? dataset-ratings { dataset-id: dataset-id, rater: tx-sender })))
    (asserts! (and (>= rating u1) (<= rating u5)) ERR-INVALID-RATING)
    (asserts! (is-some access) ERR-UNAUTHORIZED)
    (asserts! (not (is-eq tx-sender (get publisher dataset))) ERR-SELF-RATING)
    
    (if (is-some existing-rating)
        ;; Update existing rating
        (let ((old-rating (get rating (unwrap-panic existing-rating)))
              (new-rating-sum (+ (- (get rating-sum dataset) old-rating) rating)))
          (map-set dataset-ratings { dataset-id: dataset-id, rater: tx-sender }
            { rating: rating, rated-at: burn-block-height }
          )
          (map-set datasets dataset-id
            (merge dataset { rating-sum: new-rating-sum })
          )
        )
        ;; Add new rating
        (begin
          (map-set dataset-ratings { dataset-id: dataset-id, rater: tx-sender }
            { rating: rating, rated-at: burn-block-height }
          )
          (map-set datasets dataset-id
            (merge dataset {
              rating-sum: (+ (get rating-sum dataset) rating),
              rating-count: (+ (get rating-count dataset) u1)
            })
          )
        )
    )
    (ok true)
  )
)

;; Withdraw platform fees (admin only)
(define-public (withdraw-platform-fees)
  (begin
    (asserts! (is-contract-owner) ERR-OWNER-ONLY)
    (let ((fee-amount (var-get total-platform-fees)))
      (asserts! (> fee-amount u0) ERR-INSUFFICIENT-FUNDS)
      (var-set total-platform-fees u0)
      (ok fee-amount)
    )
  )
)

;; Read-only functions

(define-read-only (get-user-profile (user principal))
  (map-get? users user)
)

(define-read-only (get-model-details (model-id uint))
  (map-get? models model-id)
)

(define-read-only (get-dataset-details (dataset-id uint))
  (map-get? datasets dataset-id)
)

(define-read-only (has-model-access (model-id uint) (user principal))
  (is-some (map-get? model-access { model-id: model-id, buyer: user }))
)

(define-read-only (has-dataset-access (dataset-id uint) (user principal))
  (is-some (map-get? dataset-access { dataset-id: dataset-id, buyer: user }))
)

(define-read-only (get-model-rating (model-id uint))
  (let ((model (map-get? models model-id)))
    (match model some-model
      (if (> (get rating-count some-model) u0)
          (some (/ (get rating-sum some-model) (get rating-count some-model)))
          none
      )
      none
    )
  )
)

(define-read-only (get-dataset-rating (dataset-id uint))
  (let ((dataset (map-get? datasets dataset-id)))
    (match dataset some-dataset
      (if (> (get rating-count some-dataset) u0)
          (some (/ (get rating-sum some-dataset) (get rating-count some-dataset)))
          none
      )
      none
    )
  )
)

(define-read-only (get-marketplace-stats)
  {
    total-models: (- (var-get next-model-id) u1),
    total-datasets: (- (var-get next-dataset-id) u1),
    platform-fees-collected: (var-get total-platform-fees)
  }
)

(define-read-only (get-user-earnings (user principal))
  (default-to u0 (map-get? user-earnings user))
)