;; betting-settlement-processor
;; Automated settlement and payout distribution system for betting events with fee management and comprehensive payout tracking

;; Error Constants
(define-constant ERR-UNAUTHORIZED-ACCESS (err u100))
(define-constant ERR-BET-NOT-FOUND (err u101))
(define-constant ERR-EVENT-NOT-FOUND (err u102))
(define-constant ERR-PAYOUT-ALREADY-COMPLETED (err u103))
(define-constant ERR-INSUFFICIENT-CONTRACT-BALANCE (err u104))
(define-constant ERR-PAYOUT-EXECUTION-FAILED (err u105))
(define-constant ERR-EVENT-NOT-FINALIZED (err u106))
(define-constant ERR-EMPTY-WINNER-LIST (err u107))
(define-constant ERR-INVALID-AMOUNT (err u108))
(define-constant ERR-INVALID-ODDS (err u109))
(define-constant ERR-INVALID-PREDICTION (err u110))
(define-constant ERR-INVALID-NAME (err u111))
(define-constant ERR-INVALID-EVENT-ID (err u112))
(define-constant ERR-INVALID-BETTOR (err u113))

;; Contract Configuration
(define-constant contract-owner tx-sender)

;; State Variables
(define-data-var total-contract-balance uint u0)
(define-data-var processed-payout-count uint u0)
(define-data-var platform-fee-basis-points uint u250)
(define-data-var bet-identifier-sequence uint u1)
(define-data-var event-identifier-sequence uint u1)
(define-data-var payout-identifier-sequence uint u1)

;; Core Data Structures
(define-map betting-positions
  { bet-id: uint }
  {
    bettor: principal,
    event-id: uint,
    amount: uint,
    odds: uint,
    prediction: (string-ascii 50),
    status: (string-ascii 20),
    created-at: uint
  }
)

(define-map betting-events
  { event-id: uint }
  {
    name: (string-ascii 100),
    outcome: (optional (string-ascii 50)),
    status: (string-ascii 20),
    total-pool: uint,
    settled-at: (optional uint)
  }
)

(define-map payout-records
  { payout-id: uint }
  {
    bet-id: uint,
    winner: principal,
    amount: uint,
    fee: uint,
    status: (string-ascii 20),
    processed-at: (optional uint),
    retry-count: uint
  }
)

(define-map user-payout-history
  { winner: principal, event-id: uint }
  {
    total-winnings: uint,
    payout-count: uint,
    last-payout: uint
  }
)

;; Public Interface - Payout Operations
(define-public (execute-event-payout-batch (event-id uint))
  (let (
    (event-info (unwrap! (map-get? betting-events { event-id: event-id }) ERR-EVENT-NOT-FOUND))
  )
    (asserts! (> event-id u0) ERR-INVALID-EVENT-ID)
    (asserts! (is-eq (get status event-info) "settled") ERR-EVENT-NOT-FINALIZED)
    (asserts! (is-some (get outcome event-info)) ERR-EVENT-NOT-FINALIZED)
    (ok (finalize-winning-positions event-id (unwrap-panic (get outcome event-info))))
  )
)

(define-public (compute-bet-winnings (bet-id uint))
  (let (
    (position-data (unwrap! (map-get? betting-positions { bet-id: bet-id }) ERR-BET-NOT-FOUND))
    (stake-amount (get amount position-data))
    (odds-multiplier (get odds position-data))
  )
    (ok {
      bet-id: bet-id,
      stake: stake-amount,
      gross-winnings: (* stake-amount odds-multiplier),
      fee: (/ (* (* stake-amount odds-multiplier) (var-get platform-fee-basis-points)) u10000),
      net-winnings: (- (* stake-amount odds-multiplier) (/ (* (* stake-amount odds-multiplier) (var-get platform-fee-basis-points)) u10000))
    })
  )
)

(define-public (batch-distribute-winnings (winner-list (list 1000 { winner: principal, bet-id: uint, amount: uint })))
  (begin
    (asserts! (is-eq tx-sender contract-owner) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (> (len winner-list) u0) ERR-EMPTY-WINNER-LIST)
    (ok (fold process-individual-winner-payout winner-list u0))
  )
)

(define-public (retry-failed-payout (bet-id uint))
  (let (
    (position-data (unwrap! (map-get? betting-positions { bet-id: bet-id }) ERR-BET-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender contract-owner) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (is-eq (get status position-data) "won") ERR-PAYOUT-ALREADY-COMPLETED)
    (match (compute-bet-winnings bet-id)
      success (begin
        (unwrap! (transfer-winnings-to-bettor 
          (get bet-id success)
          (get bettor position-data)
          (get net-winnings success)
          (get fee success)
        ) ERR-PAYOUT-EXECUTION-FAILED)
        (ok true)
      )
      error (err error)
    )
  )
)

;; Public Interface - Administrative Operations
(define-public (register-betting-position (bettor principal) (event-id uint) (amount uint) (odds uint) (prediction (string-ascii 50)))
  (let (
    (new-bet-id (var-get bet-identifier-sequence))
  )
    (asserts! (is-eq tx-sender contract-owner) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (not (is-eq bettor contract-owner)) ERR-INVALID-BETTOR)
    (asserts! (> event-id u0) ERR-INVALID-EVENT-ID)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (> odds u0) ERR-INVALID-ODDS)
    (asserts! (> (len prediction) u0) ERR-INVALID-PREDICTION)
    (map-set betting-positions
      { bet-id: new-bet-id }
      {
        bettor: bettor,
        event-id: event-id,
        amount: amount,
        odds: odds,
        prediction: prediction,
        status: "pending",
        created-at: stacks-block-height
      }
    )
    (var-set bet-identifier-sequence (+ new-bet-id u1))
    (ok new-bet-id)
  )
)

(define-public (register-betting-event (name (string-ascii 100)))
  (let (
    (new-event-id (var-get event-identifier-sequence))
  )
    (asserts! (is-eq tx-sender contract-owner) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (> (len name) u0) ERR-INVALID-NAME)
    (map-set betting-events
      { event-id: new-event-id }
      {
        name: name,
        outcome: none,
        status: "active",
        total-pool: u0,
        settled-at: none
      }
    )
    (var-set event-identifier-sequence (+ new-event-id u1))
    (ok new-event-id)
  )
)

(define-public (finalize-event-outcome (event-id uint) (outcome (string-ascii 50)))
  (let (
    (event-info (unwrap! (map-get? betting-events { event-id: event-id }) ERR-EVENT-NOT-FOUND))
  )
    (asserts! (is-eq tx-sender contract-owner) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (> event-id u0) ERR-INVALID-EVENT-ID)
    (asserts! (is-eq (get status event-info) "active") ERR-EVENT-NOT-FOUND)
    (map-set betting-events
      { event-id: event-id }
      (merge event-info {
        outcome: (some outcome),
        status: "settled",
        settled-at: (some stacks-block-height)
      })
    )
    (ok true)
  )
)

;; Read-Only Query Functions
(define-read-only (query-payout-status (bet-id uint))
  (let (
    (position-data (map-get? betting-positions { bet-id: bet-id }))
  )
    (match position-data
      bet-info (ok {
        bet-id: bet-id,
        status: (get status bet-info),
        bettor: (get bettor bet-info),
        amount: (get amount bet-info)
      })
      (err ERR-BET-NOT-FOUND)
    )
  )
)

(define-read-only (query-user-payout-history (user principal) (event-id uint))
  (map-get? user-payout-history { winner: user, event-id: event-id })
)

(define-read-only (get-total-contract-balance)
  (var-get total-contract-balance)
)

(define-read-only (get-processed-payout-count)
  (var-get processed-payout-count)
)

(define-read-only (get-platform-fee-basis-points)
  (var-get platform-fee-basis-points)
)

(define-read-only (query-betting-position (bet-id uint))
  (map-get? betting-positions { bet-id: bet-id })
)

(define-read-only (query-betting-event (event-id uint))
  (map-get? betting-events { event-id: event-id })
)

;; Internal Settlement Functions
(define-private (finalize-winning-positions (event-id uint) (winning-outcome (string-ascii 50)))
  (begin
    (var-set processed-payout-count (+ (var-get processed-payout-count) u1))
    true
  )
)

(define-private (mark-losing-positions (event-id uint) (losing-outcome (string-ascii 50)))
  (begin
    true
  )
)

(define-private (update-position-status (bet-id uint) (new-status (string-ascii 20)))
  (match (map-get? betting-positions { bet-id: bet-id })
    position-data (begin
      (map-set betting-positions
        { bet-id: bet-id }
        (merge position-data { status: new-status })
      )
      true
    )
    false
  )
)

(define-private (process-individual-winner-payout (payout-info { winner: principal, bet-id: uint, amount: uint }) (accumulator uint))
  (let (
    (new-payout-id (var-get payout-identifier-sequence))
    (platform-fee (/ (* (get amount payout-info) (var-get platform-fee-basis-points)) u10000))
    (net-payout-amount (- (get amount payout-info) platform-fee))
  )
    (map-set payout-records
      { payout-id: new-payout-id }
      {
        bet-id: (get bet-id payout-info),
        winner: (get winner payout-info),
        amount: net-payout-amount,
        fee: platform-fee,
        status: "pending",
        processed-at: none,
        retry-count: u0
      }
    )
    (var-set payout-identifier-sequence (+ new-payout-id u1))
    (if (is-ok (transfer-winnings-to-bettor (get bet-id payout-info) (get winner payout-info) net-payout-amount platform-fee))
      (+ accumulator u1)
      accumulator
    )
  )
)

(define-private (transfer-winnings-to-bettor (bet-id uint) (winner principal) (amount uint) (fee uint))
  (begin
    (match (map-get? betting-positions { bet-id: bet-id })
      position-data (begin
        (update-position-status bet-id "paid")
        (match (map-get? user-payout-history { winner: winner, event-id: (get event-id position-data) })
          existing-history (map-set user-payout-history
            { winner: winner, event-id: (get event-id position-data) }
            {
              total-winnings: (+ (get total-winnings existing-history) amount),
              payout-count: (+ (get payout-count existing-history) u1),
              last-payout: stacks-block-height
            }
          )
          (map-set user-payout-history
            { winner: winner, event-id: (get event-id position-data) }
            {
              total-winnings: amount,
              payout-count: u1,
              last-payout: stacks-block-height
            }
          )
        )
        (ok true)
      )
      (err ERR-BET-NOT-FOUND)
    )
  )
)