;; Dynamic Tax Collection Protocol - Core Tax Collector Contract
;; This contract implements a progressive tax collection system with dynamic rate adjustment
;; based on earnings levels and transaction patterns.

;; Error codes
(define-constant ERR-UNAUTHORIZED (err u101))
(define-constant ERR-INVALID-AMOUNT (err u102))
(define-constant ERR-INSUFFICIENT-BALANCE (err u103))
(define-constant ERR-INVALID-RATE (err u104))
(define-constant ERR-CALCULATION-OVERFLOW (err u105))
(define-constant ERR-INVALID-BRACKET (err u106))
(define-constant ERR-CONTRACT-PAUSED (err u107))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MAX-TAX-RATE u1500) ;; 15% maximum tax rate (basis points)
(define-constant BASIS-POINTS u10000) ;; 100% in basis points
(define-constant MIN-TAXABLE-AMOUNT u100) ;; Minimum amount subject to tax

;; Tax bracket thresholds (in microSTX)
(define-constant LOW-BRACKET-THRESHOLD u10000000) ;; 10,000 STX
(define-constant HIGH-BRACKET-THRESHOLD u50000000) ;; 50,000 STX

;; Data variables for tax rates (in basis points)
(define-data-var low-bracket-rate uint u500) ;; 5%
(define-data-var medium-bracket-rate uint u800) ;; 8%
(define-data-var high-bracket-rate uint u1200) ;; 12%
(define-data-var emergency-rate uint u200) ;; 2% emergency rate

;; System state variables
(define-data-var total-tax-collected uint u0)
(define-data-var total-transactions uint u0)
(define-data-var contract-paused bool false)
(define-data-var last-rate-update uint u0)

;; Data maps for user tracking
(define-map user-earnings principal uint)
(define-map user-tax-paid principal uint)
(define-map user-transaction-count principal uint)
(define-map user-last-activity principal uint)

;; Tax collection event map for auditing
(define-map tax-collection-log
  { tx-id: uint }
  {
    taxpayer: principal,
    amount: uint,
    tax-collected: uint,
    rate-applied: uint,
    block-height: uint,
    timestamp: uint
  }
)

;; Private helper functions

;; Calculate progressive tax based on total earnings
(define-private (calculate-progressive-tax (earnings uint))
  (let (
    (low-rate (var-get low-bracket-rate))
    (medium-rate (var-get medium-bracket-rate))
    (high-rate (var-get high-bracket-rate))
  )
    (if (<= earnings LOW-BRACKET-THRESHOLD)
      low-rate
      (if (<= earnings HIGH-BRACKET-THRESHOLD)
        medium-rate
        high-rate
      )
    )
  )
)

;; Calculate tax amount from transaction amount and rate
(define-private (calculate-tax-amount (amount uint) (rate uint))
  (/ (* amount rate) BASIS-POINTS)
)

;; Update user earnings and activity
(define-private (update-user-activity (user principal) (amount uint))
  (let (
    (current-earnings (default-to u0 (map-get? user-earnings user)))
    (current-count (default-to u0 (map-get? user-transaction-count user)))
  )
    (map-set user-earnings user (+ current-earnings amount))
    (map-set user-transaction-count user (+ current-count u1))
    (map-set user-last-activity user stacks-block-height)
    true
  )
)

;; Log tax collection for audit trail
(define-private (log-tax-collection 
  (tx-id uint) 
  (taxpayer principal) 
  (amount uint) 
  (tax-amount uint) 
  (rate uint)
)
  (map-set tax-collection-log
    { tx-id: tx-id }
    {
      taxpayer: taxpayer,
      amount: amount,
      tax-collected: tax-amount,
      rate-applied: rate,
      block-height: stacks-block-height,
      timestamp: (unwrap-panic (get-stacks-block-info? time stacks-block-height))
    }
  )
)

;; Public functions

;; Main tax collection function
(define-public (collect-tax (amount uint) (taxpayer principal))
  (let (
    (current-earnings (default-to u0 (map-get? user-earnings taxpayer)))
    (tax-rate (calculate-progressive-tax current-earnings))
    (tax-amount (calculate-tax-amount amount tax-rate))
    (current-tx-count (var-get total-transactions))
  )
    ;; Check if contract is paused
    (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)
    
    ;; Validate inputs
    (asserts! (>= amount MIN-TAXABLE-AMOUNT) ERR-INVALID-AMOUNT)
    (asserts! (<= tax-rate MAX-TAX-RATE) ERR-INVALID-RATE)
    
    ;; Update user activity
    (update-user-activity taxpayer amount)
    
    ;; Update user tax paid
    (let ((current-tax-paid (default-to u0 (map-get? user-tax-paid taxpayer))))
      (map-set user-tax-paid taxpayer (+ current-tax-paid tax-amount))
    )
    
    ;; Update global statistics
    (var-set total-tax-collected (+ (var-get total-tax-collected) tax-amount))
    (var-set total-transactions (+ current-tx-count u1))
    
    ;; Log the transaction
    (log-tax-collection current-tx-count taxpayer amount tax-amount tax-rate)
    
    ;; Return collected tax amount
    (ok tax-amount)
  )
)

;; Bulk tax collection for multiple transactions
(define-public (collect-bulk-tax (transactions (list 20 {amount: uint, taxpayer: principal})))
  (let (
    (results (map process-single-tax transactions))
  )
    (ok results)
  )
)

;; Helper function for bulk processing
(define-private (process-single-tax (tx {amount: uint, taxpayer: principal}))
  (collect-tax (get amount tx) (get taxpayer tx))
)

;; Get current tax rate for a specific taxpayer
(define-public (get-current-rate (taxpayer principal))
  (let (
    (current-earnings (default-to u0 (map-get? user-earnings taxpayer)))
  )
    (ok (calculate-progressive-tax current-earnings))
  )
)

;; Calculate tax for a given amount and taxpayer (read-only)
(define-read-only (calculate-tax (amount uint) (taxpayer principal))
  (let (
    (current-earnings (default-to u0 (map-get? user-earnings taxpayer)))
    (tax-rate (calculate-progressive-tax current-earnings))
  )
    (calculate-tax-amount amount tax-rate)
  )
)

;; Emergency tax collection with fixed rate
(define-public (emergency-collect-tax (amount uint) (taxpayer principal))
  (let (
    (emergency-rate-value (var-get emergency-rate))
    (tax-amount (calculate-tax-amount amount emergency-rate-value))
    (current-tx-count (var-get total-transactions))
  )
    ;; Only contract owner can trigger emergency collection
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (>= amount MIN-TAXABLE-AMOUNT) ERR-INVALID-AMOUNT)
    
    ;; Update statistics
    (var-set total-tax-collected (+ (var-get total-tax-collected) tax-amount))
    (var-set total-transactions (+ current-tx-count u1))
    
    ;; Log emergency collection
    (log-tax-collection current-tx-count taxpayer amount tax-amount emergency-rate-value)
    
    (ok tax-amount)
  )
)

;; Read-only functions for data access

;; Get user statistics
(define-read-only (get-user-stats (user principal))
  {
    earnings: (default-to u0 (map-get? user-earnings user)),
    tax-paid: (default-to u0 (map-get? user-tax-paid user)),
    transaction-count: (default-to u0 (map-get? user-transaction-count user)),
    last-activity: (default-to u0 (map-get? user-last-activity user))
  }
)

;; Get current tax rates
(define-read-only (get-tax-rates)
  {
    low-bracket: (var-get low-bracket-rate),
    medium-bracket: (var-get medium-bracket-rate),
    high-bracket: (var-get high-bracket-rate),
    emergency-rate: (var-get emergency-rate)
  }
)

;; Get system statistics
(define-read-only (get-system-stats)
  {
    total-tax-collected: (var-get total-tax-collected),
    total-transactions: (var-get total-transactions),
    contract-paused: (var-get contract-paused),
    last-rate-update: (var-get last-rate-update)
  }
)

;; Get tax collection details by transaction ID
(define-read-only (get-tax-collection-details (tx-id uint))
  (map-get? tax-collection-log { tx-id: tx-id })
)

;; Get tax bracket thresholds
(define-read-only (get-bracket-thresholds)
  {
    low-threshold: LOW-BRACKET-THRESHOLD,
    high-threshold: HIGH-BRACKET-THRESHOLD,
    min-taxable: MIN-TAXABLE-AMOUNT
  }
)

;; Administrative functions (restricted to contract owner)

;; Update tax rates
(define-public (update-tax-rates (low uint) (medium uint) (high uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (<= low MAX-TAX-RATE) ERR-INVALID-RATE)
    (asserts! (<= medium MAX-TAX-RATE) ERR-INVALID-RATE)
    (asserts! (<= high MAX-TAX-RATE) ERR-INVALID-RATE)
    (asserts! (<= low medium) ERR-INVALID-RATE)
    (asserts! (<= medium high) ERR-INVALID-RATE)
    
    (var-set low-bracket-rate low)
    (var-set medium-bracket-rate medium)
    (var-set high-bracket-rate high)
    (var-set last-rate-update stacks-block-height)
    
    (ok true)
  )
)

;; Update emergency rate
(define-public (set-emergency-rate (rate uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (<= rate MAX-TAX-RATE) ERR-INVALID-RATE)
    
    (var-set emergency-rate rate)
    (ok true)
  )
)

;; Pause/unpause contract
(define-public (toggle-contract-pause)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set contract-paused (not (var-get contract-paused)))
    (ok (var-get contract-paused))
  )
)

;; Reset user statistics (admin function)
(define-public (reset-user-stats (user principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    
    (map-delete user-earnings user)
    (map-delete user-tax-paid user)
    (map-delete user-transaction-count user)
    (map-delete user-last-activity user)
    
    (ok true)
  )
)

