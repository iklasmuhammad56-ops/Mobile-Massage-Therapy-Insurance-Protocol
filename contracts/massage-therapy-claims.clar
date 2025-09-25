;; massage-therapy-claims
;; Automated compensation for equipment damage and liability incidents contract

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_OWNER (err u300))
(define-constant ERR_CLAIM_NOT_FOUND (err u301))
(define-constant ERR_INVALID_CLAIM_TYPE (err u302))
(define-constant ERR_CLAIM_ALREADY_PROCESSED (err u303))
(define-constant ERR_INSUFFICIENT_FUNDS (err u304))
(define-constant ERR_UNAUTHORIZED (err u305))
(define-constant ERR_INVALID_AMOUNT (err u306))
(define-constant ERR_POLICY_NOT_FOUND (err u307))
(define-constant ERR_POLICY_EXPIRED (err u308))
(define-constant ERR_CLAIM_DENIED (err u309))

;; Claim type constants
(define-constant CLAIM_EQUIPMENT_DAMAGE "equipment-damage")
(define-constant CLAIM_CLIENT_INJURY "client-injury")
(define-constant CLAIM_SERVICE_CANCELLATION "service-cancellation")
(define-constant CLAIM_THEFT "theft")
(define-constant CLAIM_LIABILITY "liability")

;; Claim status constants
(define-constant STATUS_PENDING "pending")
(define-constant STATUS_UNDER_REVIEW "under-review")
(define-constant STATUS_APPROVED "approved")
(define-constant STATUS_DENIED "denied")
(define-constant STATUS_PAID "paid")
(define-constant STATUS_CLOSED "closed")

;; Policy type constants
(define-constant POLICY_BASIC "basic")
(define-constant POLICY_PREMIUM "premium")
(define-constant POLICY_COMPREHENSIVE "comprehensive")

;; data maps and vars
(define-map insurance-policies
  { policy-id: (string-ascii 32) }
  {
    policyholder: principal,
    policy-type: (string-ascii 20),
    premium-amount: uint,
    coverage-limit: uint,
    deductible: uint,
    start-date: uint,
    end-date: uint,
    active: bool,
    claims-count: uint,
    total-paid-claims: uint
  }
)

(define-map insurance-claims
  { claim-id: (string-ascii 32) }
  {
    policy-id: (string-ascii 32),
    claimant: principal,
    claim-type: (string-ascii 30),
    incident-date: uint,
    reported-date: uint,
    description: (string-ascii 1000),
    claimed-amount: uint,
    approved-amount: uint,
    status: (string-ascii 20),
    evidence-hash: (string-ascii 64),
    adjuster: (optional principal),
    processed-date: uint,
    payment-date: uint
  }
)

(define-map claim-evidence
  { claim-id: (string-ascii 32), evidence-type: (string-ascii 50) }
  {
    evidence-hash: (string-ascii 64),
    description: (string-ascii 300),
    submitted-by: principal,
    timestamp: uint,
    verified: bool
  }
)

(define-map authorized-adjusters
  { adjuster-address: principal }
  {
    authorized: bool,
    specialization: (string-ascii 100),
    cases-handled: uint
  }
)

(define-map premium-payments
  { policy-id: (string-ascii 32), payment-period: uint }
  {
    amount-paid: uint,
    payment-date: uint,
    late-fee: uint,
    paid-by: principal
  }
)

(define-map compensation-tiers
  { tier-name: (string-ascii 30) }
  {
    min-amount: uint,
    max-amount: uint,
    processing-fee: uint,
    auto-approve-threshold: uint
  }
)

;; Counter for unique IDs
(define-data-var policy-count uint u0)
(define-data-var claim-count uint u0)
(define-data-var total-pool uint u1000000) ;; Initial insurance pool
(define-data-var total-claims-paid uint u0)

;; private functions
(define-private (is-authorized-adjuster (adjuster principal))
  (default-to false (get authorized (map-get? authorized-adjusters { adjuster-address: adjuster })))
)

(define-private (validate-claim-type (claim-type (string-ascii 30)))
  (or
    (is-eq claim-type CLAIM_EQUIPMENT_DAMAGE)
    (is-eq claim-type CLAIM_CLIENT_INJURY)
    (is-eq claim-type CLAIM_SERVICE_CANCELLATION)
    (is-eq claim-type CLAIM_THEFT)
    (is-eq claim-type CLAIM_LIABILITY)
  )
)

(define-private (validate-policy-type (policy-type (string-ascii 20)))
  (or
    (is-eq policy-type POLICY_BASIC)
    (is-eq policy-type POLICY_PREMIUM)
    (is-eq policy-type POLICY_COMPREHENSIVE)
  )
)

(define-private (calculate-coverage-limit (policy-type (string-ascii 20)))
  (if (is-eq policy-type POLICY_BASIC)
    u50000
    (if (is-eq policy-type POLICY_PREMIUM)
      u100000
      u250000
    )
  )
)

(define-private (calculate-deductible (policy-type (string-ascii 20)))
  (if (is-eq policy-type POLICY_BASIC)
    u1000
    (if (is-eq policy-type POLICY_PREMIUM)
      u500
      u250
    )
  )
)

(define-private (generate-policy-id (count uint))
  (let
    (
      (count-str (int-to-ascii count))
      (truncated-count (as-max-len? count-str u29))
      (final-id (concat "POL" (unwrap-panic truncated-count)))
    )
    (unwrap-panic (as-max-len? final-id u32))
  )
)

(define-private (generate-claim-id (count uint))
  (let
    (
      (count-str (int-to-ascii count))
      (truncated-count (as-max-len? count-str u29))
      (final-id (concat "CLM" (unwrap-panic truncated-count)))
    )
    (unwrap-panic (as-max-len? final-id u32))
  )
)

(define-private (is-policy-active (policy-data (tuple (policyholder principal) (policy-type (string-ascii 20)) (premium-amount uint) (coverage-limit uint) (deductible uint) (start-date uint) (end-date uint) (active bool) (claims-count uint) (total-paid-claims uint))))
  (and
    (get active policy-data)
    (<= (get start-date policy-data) stacks-block-height)
    (>= (get end-date policy-data) stacks-block-height)
  )
)

;; public functions

;; Create insurance policy
(define-public (create-policy
  (policy-type (string-ascii 20))
  (premium-amount uint)
  )
  (let
    (
      (new-count (+ (var-get policy-count) u1))
      (policy-id (generate-policy-id new-count))
      (coverage-limit (calculate-coverage-limit policy-type))
      (deductible (calculate-deductible policy-type))
    )
    (asserts! (validate-policy-type policy-type) (err u310))
    (asserts! (> premium-amount u0) ERR_INVALID_AMOUNT)
    
    (map-set insurance-policies
      { policy-id: policy-id }
      {
        policyholder: tx-sender,
        policy-type: policy-type,
        premium-amount: premium-amount,
        coverage-limit: coverage-limit,
        deductible: deductible,
        start-date: stacks-block-height,
        end-date: (+ stacks-block-height u52560), ;; 1 year
        active: true,
        claims-count: u0,
        total-paid-claims: u0
      }
    )
    
    (var-set policy-count new-count)
    (ok policy-id)
  )
)

;; File insurance claim
(define-public (file-claim
  (policy-id (string-ascii 32))
  (claim-type (string-ascii 30))
  (incident-date uint)
  (description (string-ascii 1000))
  (claimed-amount uint)
  (evidence-hash (string-ascii 64))
  )
  (let
    (
      (new-count (+ (var-get claim-count) u1))
      (claim-id (generate-claim-id new-count))
      (policy-data (unwrap! (map-get? insurance-policies { policy-id: policy-id }) ERR_POLICY_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get policyholder policy-data)) ERR_UNAUTHORIZED)
    (asserts! (validate-claim-type claim-type) ERR_INVALID_CLAIM_TYPE)
    (asserts! (is-policy-active policy-data) ERR_POLICY_EXPIRED)
    (asserts! (> claimed-amount u0) ERR_INVALID_AMOUNT)
    (asserts! (<= claimed-amount (get coverage-limit policy-data)) ERR_INVALID_AMOUNT)
    
    (map-set insurance-claims
      { claim-id: claim-id }
      {
        policy-id: policy-id,
        claimant: tx-sender,
        claim-type: claim-type,
        incident-date: incident-date,
        reported-date: stacks-block-height,
        description: description,
        claimed-amount: claimed-amount,
        approved-amount: u0,
        status: STATUS_PENDING,
        evidence-hash: evidence-hash,
        adjuster: none,
        processed-date: u0,
        payment-date: u0
      }
    )
    
    ;; Update policy claims count
    (map-set insurance-policies
      { policy-id: policy-id }
      (merge policy-data {
        claims-count: (+ (get claims-count policy-data) u1)
      })
    )
    
    (var-set claim-count new-count)
    (ok claim-id)
  )
)

;; Assign adjuster to claim
(define-public (assign-adjuster
  (claim-id (string-ascii 32))
  (adjuster-address principal)
  )
  (let
    (
      (claim-data (unwrap! (map-get? insurance-claims { claim-id: claim-id }) ERR_CLAIM_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_OWNER)
    (asserts! (is-authorized-adjuster adjuster-address) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status claim-data) STATUS_PENDING) ERR_CLAIM_ALREADY_PROCESSED)
    
    (map-set insurance-claims
      { claim-id: claim-id }
      (merge claim-data {
        adjuster: (some adjuster-address),
        status: STATUS_UNDER_REVIEW
      })
    )
    
    (ok true)
  )
)

;; Process claim decision
(define-public (process-claim
  (claim-id (string-ascii 32))
  (approved bool)
  (approved-amount uint)
  )
  (let
    (
      (claim-data (unwrap! (map-get? insurance-claims { claim-id: claim-id }) ERR_CLAIM_NOT_FOUND))
      (policy-data (unwrap! (map-get? insurance-policies { policy-id: (get policy-id claim-data) }) ERR_POLICY_NOT_FOUND))
      (adjuster (unwrap! (get adjuster claim-data) ERR_UNAUTHORIZED))
    )
    (asserts! (is-eq tx-sender adjuster) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status claim-data) STATUS_UNDER_REVIEW) ERR_CLAIM_ALREADY_PROCESSED)
    
    (if approved
      (begin
        (asserts! (<= approved-amount (get claimed-amount claim-data)) ERR_INVALID_AMOUNT)
        (asserts! (>= approved-amount (get deductible policy-data)) ERR_INVALID_AMOUNT)
        (map-set insurance-claims
          { claim-id: claim-id }
          (merge claim-data {
            approved-amount: approved-amount,
            status: STATUS_APPROVED,
            processed-date: stacks-block-height
          })
        )
      )
      (map-set insurance-claims
        { claim-id: claim-id }
        (merge claim-data {
          status: STATUS_DENIED,
          processed-date: stacks-block-height
        })
      )
    )
    
    (ok true)
  )
)

;; Pay approved claim
(define-public (pay-claim (claim-id (string-ascii 32)))
  (let
    (
      (claim-data (unwrap! (map-get? insurance-claims { claim-id: claim-id }) ERR_CLAIM_NOT_FOUND))
      (policy-data (unwrap! (map-get? insurance-policies { policy-id: (get policy-id claim-data) }) ERR_POLICY_NOT_FOUND))
      (payment-amount (- (get approved-amount claim-data) (get deductible policy-data)))
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_OWNER)
    (asserts! (is-eq (get status claim-data) STATUS_APPROVED) (err u311))
    (asserts! (>= (var-get total-pool) payment-amount) ERR_INSUFFICIENT_FUNDS)
    
    ;; Update claim status
    (map-set insurance-claims
      { claim-id: claim-id }
      (merge claim-data {
        status: STATUS_PAID,
        payment-date: stacks-block-height
      })
    )
    
    ;; Update policy total paid claims
    (map-set insurance-policies
      { policy-id: (get policy-id claim-data) }
      (merge policy-data {
        total-paid-claims: (+ (get total-paid-claims policy-data) payment-amount)
      })
    )
    
    ;; Update contract totals
    (var-set total-pool (- (var-get total-pool) payment-amount))
    (var-set total-claims-paid (+ (var-get total-claims-paid) payment-amount))
    
    (ok payment-amount)
  )
)

;; Submit evidence for claim
(define-public (submit-evidence
  (claim-id (string-ascii 32))
  (evidence-type (string-ascii 50))
  (evidence-hash (string-ascii 64))
  (description (string-ascii 300))
  )
  (let
    (
      (claim-data (unwrap! (map-get? insurance-claims { claim-id: claim-id }) ERR_CLAIM_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get claimant claim-data)) ERR_UNAUTHORIZED)
    
    (map-set claim-evidence
      { claim-id: claim-id, evidence-type: evidence-type }
      {
        evidence-hash: evidence-hash,
        description: description,
        submitted-by: tx-sender,
        timestamp: stacks-block-height,
        verified: false
      }
    )
    
    (ok true)
  )
)

;; Pay premium
(define-public (pay-premium
  (policy-id (string-ascii 32))
  (payment-period uint)
  (amount uint)
  )
  (let
    (
      (policy-data (unwrap! (map-get? insurance-policies { policy-id: policy-id }) ERR_POLICY_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get policyholder policy-data)) ERR_UNAUTHORIZED)
    (asserts! (>= amount (get premium-amount policy-data)) ERR_INVALID_AMOUNT)
    
    (map-set premium-payments
      { policy-id: policy-id, payment-period: payment-period }
      {
        amount-paid: amount,
        payment-date: stacks-block-height,
        late-fee: u0,
        paid-by: tx-sender
      }
    )
    
    ;; Add premium to insurance pool
    (var-set total-pool (+ (var-get total-pool) amount))
    
    (ok true)
  )
)

;; Authorize adjuster
(define-public (authorize-adjuster
  (adjuster-address principal)
  (specialization (string-ascii 100))
  )
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_OWNER)
    (map-set authorized-adjusters
      { adjuster-address: adjuster-address }
      {
        authorized: true,
        specialization: specialization,
        cases-handled: u0
      }
    )
    (ok true)
  )
)

;; read only functions

;; Get policy details
(define-read-only (get-policy-details (policy-id (string-ascii 32)))
  (map-get? insurance-policies { policy-id: policy-id })
)

;; Get claim details
(define-read-only (get-claim-details (claim-id (string-ascii 32)))
  (map-get? insurance-claims { claim-id: claim-id })
)

;; Get evidence details
(define-read-only (get-evidence-details (claim-id (string-ascii 32)) (evidence-type (string-ascii 50)))
  (map-get? claim-evidence { claim-id: claim-id, evidence-type: evidence-type })
)

;; Check if adjuster is authorized
(define-read-only (is-adjuster-authorized (adjuster-address principal))
  (is-authorized-adjuster adjuster-address)
)

;; Get premium payment details
(define-read-only (get-premium-payment (policy-id (string-ascii 32)) (payment-period uint))
  (map-get? premium-payments { policy-id: policy-id, payment-period: payment-period })
)

;; Get total insurance pool
(define-read-only (get-total-pool)
  (var-get total-pool)
)

;; Get total claims paid
(define-read-only (get-total-claims-paid)
  (var-get total-claims-paid)
)

;; Get policy count
(define-read-only (get-policy-count)
  (var-get policy-count)
)

;; Get claim count
(define-read-only (get-claim-count)
  (var-get claim-count)
)
