# Betting Settlement Processor

Automated settlement and payout distribution system for betting events with comprehensive fee management and payout tracking capabilities.

## Overview

This smart contract provides a complete infrastructure for managing betting positions, event outcomes, and automated payout distribution. It handles the entire lifecycle from bet registration through event settlement to winner payout processing, including fee collection and retry mechanisms for failed transactions.

## Core Features

### Betting Position Management
- Register individual betting positions with customizable odds and predictions
- Track bet status through lifecycle: pending, won, lost, paid
- Automatic sequence generation for unique bet identifiers
- Complete audit trail with block height timestamps

### Event Management
- Create and manage betting events with descriptive names
- Finalize event outcomes to trigger settlement processes
- Track event status: active, settled
- Maintain comprehensive event pool statistics

### Payout Processing
- Automated batch payout distribution for winning positions
- Fee calculation and deduction using basis points system
- Retry mechanism for failed payout transactions
- Individual payout record tracking with retry counts

### Financial Tracking
- User-level payout history per event
- Aggregate statistics: total winnings, payout counts, last payout time
- Platform fee management (default: 2.5% or 250 basis points)
- Contract-level balance and processed payout counters

## Data Structures

### Betting Positions
```clarity
{
  bet-id: uint,
  bettor: principal,
  event-id: uint,
  amount: uint,
  odds: uint,
  prediction: (string-ascii 50),
  status: (string-ascii 20),
  created-at: uint
}
```

### Betting Events
```clarity
{
  event-id: uint,
  name: (string-ascii 100),
  outcome: (optional (string-ascii 50)),
  status: (string-ascii 20),
  total-pool: uint,
  settled-at: (optional uint)
}
```

### Payout Records
```clarity
{
  payout-id: uint,
  bet-id: uint,
  winner: principal,
  amount: uint,
  fee: uint,
  status: (string-ascii 20),
  processed-at: (optional uint),
  retry-count: uint
}
```

### User Payout History
```clarity
{
  winner: principal,
  event-id: uint,
  total-winnings: uint,
  payout-count: uint,
  last-payout: uint
}
```

## Public Functions

### Payout Operations

#### execute-event-payout-batch
```clarity
(define-public (execute-event-payout-batch (event-id uint)))
```
Initiates automated payout processing for all winning positions in a settled event.

Parameters:
- `event-id`: Identifier of the event to process payouts for

Returns: `(response bool uint)`

Requirements:
- Event must exist and be in "settled" status
- Event must have a defined outcome
- Valid event ID (greater than 0)

#### compute-bet-winnings
```clarity
(define-public (compute-bet-winnings (bet-id uint)))
```
Calculates gross winnings, platform fees, and net winnings for a specific bet.

Parameters:
- `bet-id`: Identifier of the betting position

Returns: `(response { bet-id: uint, stake: uint, gross-winnings: uint, fee: uint, net-winnings: uint } uint)`

#### batch-distribute-winnings
```clarity
(define-public (batch-distribute-winnings (winner-list (list 1000 { winner: principal, bet-id: uint, amount: uint }))))
```
Processes multiple winner payouts in a single transaction (up to 1000 winners).

Parameters:
- `winner-list`: List of payout specifications

Returns: `(response uint uint)`

Requirements:
- Only callable by contract owner
- Winner list must not be empty

#### retry-failed-payout
```clarity
(define-public (retry-failed-payout (bet-id uint)))
```
Attempts to reprocess a failed payout for a winning bet.

Parameters:
- `bet-id`: Identifier of the bet to retry payout for

Returns: `(response bool uint)`

Requirements:
- Only callable by contract owner
- Bet must exist and be in "won" status

### Administrative Operations

#### register-betting-position
```clarity
(define-public (register-betting-position (bettor principal) (event-id uint) (amount uint) (odds uint) (prediction (string-ascii 50))))
```
Creates a new betting position for a specified bettor.

Parameters:
- `bettor`: Principal address of the bettor
- `event-id`: Event identifier for the bet
- `amount`: Stake amount
- `odds`: Odds multiplier for the bet
- `prediction`: Bettor's prediction text

Returns: `(response uint uint)` (returns new bet-id)

Requirements:
- Only callable by contract owner
- Bettor cannot be contract owner
- All parameters must be valid (positive amounts, non-empty prediction)

#### register-betting-event
```clarity
(define-public (register-betting-event (name (string-ascii 100))))
```
Creates a new betting event.

Parameters:
- `name`: Descriptive name for the event

Returns: `(response uint uint)` (returns new event-id)

Requirements:
- Only callable by contract owner
- Name must not be empty

#### finalize-event-outcome
```clarity
(define-public (finalize-event-outcome (event-id uint) (outcome (string-ascii 50))))
```
Sets the final outcome for an event and changes status to "settled".

Parameters:
- `event-id`: Identifier of the event
- `outcome`: Final outcome description

Returns: `(response bool uint)`

Requirements:
- Only callable by contract owner
- Event must exist and be in "active" status

## Read-Only Functions

### query-payout-status
```clarity
(define-read-only (query-payout-status (bet-id uint)))
```
Retrieves current payout status information for a bet.

Returns: `(response { bet-id: uint, status: (string-ascii 20), bettor: principal, amount: uint } uint)`

### query-user-payout-history
```clarity
(define-read-only (query-user-payout-history (user principal) (event-id uint)))
```
Retrieves aggregated payout history for a user in a specific event.

Returns: `(optional { total-winnings: uint, payout-count: uint, last-payout: uint })`

### query-betting-position
```clarity
(define-read-only (query-betting-position (bet-id uint)))
```
Retrieves complete information about a betting position.

### query-betting-event
```clarity
(define-read-only (query-betting-event (event-id uint)))
```
Retrieves complete information about a betting event.

### get-total-contract-balance
```clarity
(define-read-only (get-total-contract-balance))
```
Returns the total contract balance tracker value.

### get-processed-payout-count
```clarity
(define-read-only (get-processed-payout-count))
```
Returns the total number of processed payouts.

### get-platform-fee-basis-points
```clarity
(define-read-only (get-platform-fee-basis-points))
```
Returns the current platform fee rate in basis points (default: 250 = 2.5%).

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | ERR-UNAUTHORIZED-ACCESS | Caller is not authorized to perform this action |
| u101 | ERR-BET-NOT-FOUND | Specified bet ID does not exist |
| u102 | ERR-EVENT-NOT-FOUND | Specified event ID does not exist |
| u103 | ERR-PAYOUT-ALREADY-COMPLETED | Payout has already been processed |
| u104 | ERR-INSUFFICIENT-CONTRACT-BALANCE | Contract lacks sufficient balance |
| u105 | ERR-PAYOUT-EXECUTION-FAILED | Payout transfer failed |
| u106 | ERR-EVENT-NOT-FINALIZED | Event has not been settled yet |
| u107 | ERR-EMPTY-WINNER-LIST | Winner list cannot be empty |
| u108 | ERR-INVALID-AMOUNT | Amount must be greater than zero |
| u109 | ERR-INVALID-ODDS | Odds must be greater than zero |
| u110 | ERR-INVALID-PREDICTION | Prediction cannot be empty |
| u111 | ERR-INVALID-NAME | Name cannot be empty |
| u112 | ERR-INVALID-EVENT-ID | Event ID must be greater than zero |
| u113 | ERR-INVALID-BETTOR | Invalid bettor principal |