;; Election Funding Tracker Smart Contract
;; Transparent monitoring of political campaign donations and expenditures

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-amount (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-campaign-closed (err u105))
(define-constant err-campaign-not-active (err u106))
(define-constant err-exceeds-limit (err u107))
(define-constant err-invalid-params (err u108))
(define-constant err-insufficient-funds (err u109))

;; Maximum donation per donor per campaign (in micro-STX)
(define-constant max-donation-per-donor u100000000000) ;; 100,000 STX

;; Data Variables
(define-data-var campaign-nonce uint u0)
(define-data-var donation-nonce uint u0)
(define-data-var expenditure-nonce uint u0)

;; Campaign status types
(define-constant status-active u1)
(define-constant status-closed u2)
(define-constant status-suspended u3)

;; Expenditure categories
(define-constant category-advertising u1)
(define-constant category-staff u2)
(define-constant category-events u3)
(define-constant category-travel u4)
(define-constant category-operations u5)
(define-constant category-other u6)

;; Data Maps

;; Campaign registry
(define-map campaigns
  { campaign-id: uint }
  {
    campaign-manager: principal,
    candidate-name: (string-ascii 100),
    office-title: (string-ascii 100),
    election-year: uint,
    funding-goal: uint,
    total-raised: uint,
    total-spent: uint,
    status: uint,
    created-at: uint,
    closed-at: (optional uint)
  }
)

;; Donation records
(define-map donations
  { donation-id: uint }
  {
    campaign-id: uint,
    donor: principal,
    amount: uint,
    donor-name: (optional (string-ascii 100)),
    donor-type: (string-ascii 20),
    timestamp: uint,
    block-height: uint
  }
)

;; Expenditure records
(define-map expenditures
  { expenditure-id: uint }
  {
    campaign-id: uint,
    amount: uint,
    category: uint,
    description: (string-ascii 200),
    recipient: (string-ascii 100),
    authorized-by: principal,
    timestamp: uint,
    block-height: uint,
    receipt-hash: (optional (buff 32))
  }
)

;; Track total donations per donor per campaign
(define-map donor-campaign-totals
  { donor: principal, campaign-id: uint }
  { total-donated: uint }
)

;; Track campaign expenditures by category
(define-map campaign-category-spending
  { campaign-id: uint, category: uint }
  { total-spent: uint }
)

;; Campaign team members (authorized to record expenditures)
(define-map campaign-team
  { campaign-id: uint, member: principal }
  { authorized: bool, role: (string-ascii 50) }
)

;; Campaign donation list (for iteration)
(define-map campaign-donations
  { campaign-id: uint, donation-index: uint }
  { donation-id: uint }
)

(define-map campaign-donation-counts
  { campaign-id: uint }
  { count: uint }
)

;; Campaign expenditure list (for iteration)
(define-map campaign-expenditures
  { campaign-id: uint, expenditure-index: uint }
  { expenditure-id: uint }
)

(define-map campaign-expenditure-counts
  { campaign-id: uint }
  { count: uint }
)

;; Read-only functions

;; Get campaign details
(define-read-only (get-campaign (campaign-id uint))
  (map-get? campaigns { campaign-id: campaign-id })
)

;; Get donation details
(define-read-only (get-donation (donation-id uint))
  (map-get? donations { donation-id: donation-id })
)

;; Get expenditure details
(define-read-only (get-expenditure (expenditure-id uint))
  (map-get? expenditures { expenditure-id: expenditure-id })
)

;; Get total donated by a donor to a specific campaign
(define-read-only (get-donor-total (donor principal) (campaign-id uint))
  (default-to 
    { total-donated: u0 }
    (map-get? donor-campaign-totals { donor: donor, campaign-id: campaign-id })
  )
)

;; Get category spending for a campaign
(define-read-only (get-category-spending (campaign-id uint) (category uint))
  (default-to
    { total-spent: u0 }
    (map-get? campaign-category-spending { campaign-id: campaign-id, category: category })
  )
)

;; Check if principal is authorized team member
(define-read-only (is-team-member (campaign-id uint) (member principal))
  (default-to
    { authorized: false, role: "" }
    (map-get? campaign-team { campaign-id: campaign-id, member: member })
  )
)

;; Get campaign balance (raised - spent)
(define-read-only (get-campaign-balance (campaign-id uint))
  (match (map-get? campaigns { campaign-id: campaign-id })
    campaign (ok (- (get total-raised campaign) (get total-spent campaign)))
    err-not-found
  )
)

;; Get campaign donation count
(define-read-only (get-campaign-donation-count (campaign-id uint))
  (default-to
    { count: u0 }
    (map-get? campaign-donation-counts { campaign-id: campaign-id })
  )
)

;; Get campaign expenditure count
(define-read-only (get-campaign-expenditure-count (campaign-id uint))
  (default-to
    { count: u0 }
    (map-get? campaign-expenditure-counts { campaign-id: campaign-id })
  )
)

;; Get donation by campaign index
(define-read-only (get-campaign-donation-by-index (campaign-id uint) (index uint))
  (match (map-get? campaign-donations { campaign-id: campaign-id, donation-index: index })
    entry (map-get? donations { donation-id: (get donation-id entry) })
    none
  )
)

;; Get expenditure by campaign index
(define-read-only (get-campaign-expenditure-by-index (campaign-id uint) (index uint))
  (match (map-get? campaign-expenditures { campaign-id: campaign-id, expenditure-index: index })
    entry (map-get? expenditures { expenditure-id: (get expenditure-id entry) })
    none
  )
)

;; Calculate remaining donation capacity for a donor
(define-read-only (get-remaining-donation-capacity (donor principal) (campaign-id uint))
  (let
    (
      (current-total (get total-donated (get-donor-total donor campaign-id)))
    )
    (ok (- max-donation-per-donor current-total))
  )
)

;; Get current nonces
(define-read-only (get-campaign-nonce)
  (ok (var-get campaign-nonce))
)

(define-read-only (get-donation-nonce)
  (ok (var-get donation-nonce))
)

(define-read-only (get-expenditure-nonce)
  (ok (var-get expenditure-nonce))
)

;; Public functions

;; Register a new campaign
(define-public (register-campaign 
    (candidate-name (string-ascii 100))
    (office-title (string-ascii 100))
    (election-year uint)
    (funding-goal uint))
  (let
    (
      (campaign-id (var-get campaign-nonce))
    )
    (asserts! (> election-year u2020) err-invalid-params)
    (asserts! (> funding-goal u0) err-invalid-params)
    (asserts! (> (len candidate-name) u0) err-invalid-params)
    (asserts! (> (len office-title) u0) err-invalid-params)
    
    (map-set campaigns
      { campaign-id: campaign-id }
      {
        campaign-manager: tx-sender,
        candidate-name: candidate-name,
        office-title: office-title,
        election-year: election-year,
        funding-goal: funding-goal,
        total-raised: u0,
        total-spent: u0,
        status: status-active,
        created-at: stacks-block-height,
        closed-at: none
      }
    )
    
    ;; Add campaign manager as team member
    (map-set campaign-team
      { campaign-id: campaign-id, member: tx-sender }
      { authorized: true, role: "manager" }
    )
    
    ;; Initialize counters
    (map-set campaign-donation-counts { campaign-id: campaign-id } { count: u0 })
    (map-set campaign-expenditure-counts { campaign-id: campaign-id } { count: u0 })
    
    (var-set campaign-nonce (+ campaign-id u1))
    (ok campaign-id)
  )
)

;; Record a donation
(define-public (record-donation
    (campaign-id uint)
    (amount uint)
    (donor-name (optional (string-ascii 100)))
    (donor-type (string-ascii 20)))
  (let
    (
      (donation-id (var-get donation-nonce))
      (campaign (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found))
      (current-donor-total (get total-donated (get-donor-total tx-sender campaign-id)))
      (new-donor-total (+ current-donor-total amount))
      (donation-count (get count (get-campaign-donation-count campaign-id)))
    )
    ;; Validation checks
    (asserts! (is-eq (get status campaign) status-active) err-campaign-not-active)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (<= new-donor-total max-donation-per-donor) err-exceeds-limit)
    (asserts! (> (len donor-type) u0) err-invalid-params)
    
    ;; Record donation
    (map-set donations
      { donation-id: donation-id }
      {
        campaign-id: campaign-id,
        donor: tx-sender,
        amount: amount,
        donor-name: donor-name,
        donor-type: donor-type,
        timestamp: stacks-block-height,
        block-height: stacks-block-height
      }
    )
    
    ;; Update donor total
    (map-set donor-campaign-totals
      { donor: tx-sender, campaign-id: campaign-id }
      { total-donated: new-donor-total }
    )
    
    ;; Update campaign total
    (map-set campaigns
      { campaign-id: campaign-id }
      (merge campaign { total-raised: (+ (get total-raised campaign) amount) })
    )
    
    ;; Add to campaign donation list
    (map-set campaign-donations
      { campaign-id: campaign-id, donation-index: donation-count }
      { donation-id: donation-id }
    )
    
    (map-set campaign-donation-counts
      { campaign-id: campaign-id }
      { count: (+ donation-count u1) }
    )
    
    (var-set donation-nonce (+ donation-id u1))
    (ok donation-id)
  )
)

;; Record an expenditure
(define-public (record-expenditure
    (campaign-id uint)
    (amount uint)
    (category uint)
    (description (string-ascii 200))
    (recipient (string-ascii 100))
    (receipt-hash (optional (buff 32))))
  (let
    (
      (expenditure-id (var-get expenditure-nonce))
      (campaign (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found))
      (team-member (get authorized (is-team-member campaign-id tx-sender)))
      (current-balance (- (get total-raised campaign) (get total-spent campaign)))
      (category-total (get total-spent (get-category-spending campaign-id category)))
      (expenditure-count (get count (get-campaign-expenditure-count campaign-id)))
    )
    ;; Authorization checks
    (asserts! (or (is-eq tx-sender (get campaign-manager campaign)) team-member) err-unauthorized)
    (asserts! (is-eq (get status campaign) status-active) err-campaign-not-active)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (<= amount current-balance) err-insufficient-funds)
    (asserts! (>= category u1) err-invalid-params)
    (asserts! (<= category u6) err-invalid-params)
    (asserts! (> (len description) u0) err-invalid-params)
    (asserts! (> (len recipient) u0) err-invalid-params)
    
    ;; Record expenditure
    (map-set expenditures
      { expenditure-id: expenditure-id }
      {
        campaign-id: campaign-id,
        amount: amount,
        category: category,
        description: description,
        recipient: recipient,
        authorized-by: tx-sender,
        timestamp: stacks-block-height,
        block-height: stacks-block-height,
        receipt-hash: receipt-hash
      }
    )
    
    ;; Update campaign total spent
    (map-set campaigns
      { campaign-id: campaign-id }
      (merge campaign { total-spent: (+ (get total-spent campaign) amount) })
    )
    
    ;; Update category spending
    (map-set campaign-category-spending
      { campaign-id: campaign-id, category: category }
      { total-spent: (+ category-total amount) }
    )
    
    ;; Add to campaign expenditure list
    (map-set campaign-expenditures
      { campaign-id: campaign-id, expenditure-index: expenditure-count }
      { expenditure-id: expenditure-id }
    )
    
    (map-set campaign-expenditure-counts
      { campaign-id: campaign-id }
      { count: (+ expenditure-count u1) }
    )
    
    (var-set expenditure-nonce (+ expenditure-id u1))
    (ok expenditure-id)
  )
)

;; Add team member to campaign
(define-public (add-team-member
    (campaign-id uint)
    (member principal)
    (role (string-ascii 50)))
  (let
    (
      (campaign (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get campaign-manager campaign)) err-unauthorized)
    (asserts! (> (len role) u0) err-invalid-params)
    
    (map-set campaign-team
      { campaign-id: campaign-id, member: member }
      { authorized: true, role: role }
    )
    (ok true)
  )
)

;; Remove team member from campaign
(define-public (remove-team-member
    (campaign-id uint)
    (member principal))
  (let
    (
      (campaign (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get campaign-manager campaign)) err-unauthorized)
    (asserts! (not (is-eq member (get campaign-manager campaign))) err-invalid-params)
    
    (map-set campaign-team
      { campaign-id: campaign-id, member: member }
      { authorized: false, role: "" }
    )
    (ok true)
  )
)

;; Update campaign status
(define-public (update-campaign-status
    (campaign-id uint)
    (new-status uint))
  (let
    (
      (campaign (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get campaign-manager campaign)) err-unauthorized)
    (asserts! (>= new-status u1) err-invalid-params)
    (asserts! (<= new-status u3) err-invalid-params)
    
    (map-set campaigns
      { campaign-id: campaign-id }
      (merge campaign {
        status: new-status,
        closed-at: (if (is-eq new-status status-closed) (some stacks-block-height) (get closed-at campaign))
      })
    )
    (ok true)
  )
)

;; Transfer campaign manager role
(define-public (transfer-campaign-manager
    (campaign-id uint)
    (new-manager principal))
  (let
    (
      (campaign (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get campaign-manager campaign)) err-unauthorized)
    
    ;; Update campaign manager
    (map-set campaigns
      { campaign-id: campaign-id }
      (merge campaign { campaign-manager: new-manager })
    )
    
    ;; Add new manager to team
    (map-set campaign-team
      { campaign-id: campaign-id, member: new-manager }
      { authorized: true, role: "manager" }
    )
    
    (ok true)
  )
)

;; title: election-funding-tracker
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

