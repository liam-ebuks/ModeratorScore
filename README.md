# ModeratorScore

A community moderation reputation smart contract built on the Stacks blockchain using Clarity. This contract measures moderation effectiveness, tracks bias metrics, and manages appeal rates through community-validated scoring oracles.

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Technical Specifications](#technical-specifications)
- [Installation](#installation)
- [Usage Examples](#usage-examples)
- [Contract Functions](#contract-functions)
- [Deployment Guide](#deployment-guide)
- [Security Notes](#security-notes)
- [License](#license)

## Overview

ModeratorScore provides a transparent, on-chain system for tracking and evaluating community moderator performance. The contract implements a weighted scoring algorithm that considers:

- **Effectiveness Score (40%)**: Ratio of successful to total moderation actions
- **Bias Score (30%)**: Tracks overturned decisions indicating potential bias
- **Appeal Rate (30%)**: Measures how frequently actions are appealed

Community members can register as oracles to validate moderation decisions and vote on appeals, creating a decentralized governance layer for moderator accountability.

## Features

### Moderator Management
- Self-registration for moderators
- Comprehensive action tracking (warnings, mutes, bans, content removals)
- Real-time score calculation and updates
- Admin controls for activating/deactivating moderators

### Oracle Validation System
- Stake-based oracle registration (minimum 1 STX)
- Community validation of moderation actions
- Conflict-of-interest prevention (no self-voting)
- Oracle accuracy tracking

### Appeal Process
- User-initiated appeals against moderation actions
- Oracle voting on appeal outcomes
- Minimum vote threshold for resolution
- Automatic moderator score adjustment on overturned decisions

### Bias Tracking
- Category-based bias monitoring
- Per-category overturn statistics
- Owner-managed bias data recording

### Scoring System
- Composite score calculation using weighted metrics
- Basis point precision (10000 = 100%)
- Default scores for new moderators
- Dynamic score updates on each action/resolution

## Technical Specifications

| Specification | Value |
|--------------|-------|
| Blockchain | Stacks |
| Language | Clarity |
| Version | 1.0.0 |
| Max Score | 10000 (100.00%) |
| Min Oracle Stake | 1,000,000 microSTX (1 STX) |
| Min Votes for Validation | 3 |

### Action Types

| Type | Value | Description |
|------|-------|-------------|
| Warning | 1 | User warning issued |
| Mute | 2 | Temporary mute applied |
| Ban | 3 | User ban enacted |
| Content Removal | 4 | Content removed |

### Appeal Statuses

| Status | Value | Description |
|--------|-------|-------------|
| Pending | 0 | Awaiting oracle votes |
| Upheld | 1 | Original decision maintained |
| Overturned | 2 | Original decision reversed |

### Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | ERR-NOT-AUTHORIZED | Caller lacks permission |
| u101 | ERR-MODERATOR-NOT-FOUND | Moderator not registered |
| u102 | ERR-ALREADY-REGISTERED | Already registered |
| u103 | ERR-INVALID-SCORE | Invalid score value |
| u104 | ERR-ACTION-NOT-FOUND | Action ID not found |
| u105 | ERR-ALREADY-VOTED | Vote already cast |
| u106 | ERR-ORACLE-NOT-FOUND | Oracle not registered |
| u107 | ERR-APPEAL-NOT-FOUND | Appeal ID not found |
| u108 | ERR-INVALID-STATUS | Invalid status value |
| u109 | ERR-SELF-VOTE-NOT-ALLOWED | Cannot vote on own items |
| u110 | ERR-INSUFFICIENT-STAKE | Stake below minimum |
| u111 | ERR-APPEAL-ALREADY-RESOLVED | Appeal already finalized |

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v1.0.0 or higher
- [Node.js](https://nodejs.org/) v16 or higher (for testing)

### Setup

1. Clone the repository:
```bash
git clone https://github.com/your-org/ModeratorScore.git
cd ModeratorScore
```

2. Install dependencies:
```bash
cd ModeratorScore_contract
npm install
```

3. Run tests:
```bash
clarinet test
```

4. Start local development console:
```bash
clarinet console
```

## Usage Examples

### Register as a Moderator

```clarity
(contract-call? .ModeratorScore register-moderator)
;; Returns: (ok true)
```

### Register as an Oracle (with 2 STX stake)

```clarity
(contract-call? .ModeratorScore register-oracle u2000000)
;; Returns: (ok true)
```

### Record a Moderation Action

```clarity
;; Record a warning action
(contract-call? .ModeratorScore record-action
    'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7  ;; target user
    u1                                             ;; action type (warning)
    0x1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef  ;; reason hash
)
;; Returns: (ok u0) - action ID
```

### Validate a Moderation Action (Oracle)

```clarity
(contract-call? .ModeratorScore validate-action u0 true)
;; Returns: (ok true)
```

### File an Appeal (Target User)

```clarity
(contract-call? .ModeratorScore file-appeal
    u0  ;; action ID
    0xabcdef1234567890abcdef1234567890abcdef1234567890abcdef1234567890  ;; reason hash
)
;; Returns: (ok u0) - appeal ID
```

### Vote on an Appeal (Oracle)

```clarity
;; Vote to uphold the original decision
(contract-call? .ModeratorScore vote-on-appeal u0 true)
;; Returns: (ok true)

;; Vote to overturn the decision
(contract-call? .ModeratorScore vote-on-appeal u0 false)
;; Returns: (ok true)
```

### Resolve an Appeal

```clarity
(contract-call? .ModeratorScore resolve-appeal u0)
;; Returns: (ok u1) for upheld, (ok u2) for overturned
```

### Query Moderator Score

```clarity
(contract-call? .ModeratorScore get-moderator-score 'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7)
;; Returns: (some u7500) - composite score in basis points
```

### Get Detailed Moderator Metrics

```clarity
(contract-call? .ModeratorScore get-moderator-metrics 'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7)
;; Returns: (some { effectiveness: u5000, bias: u10000, appeal-rate: u10000, composite: u7500 })
```

## Contract Functions

### Public Functions

| Function | Parameters | Description |
|----------|------------|-------------|
| `register-moderator` | None | Register caller as a moderator |
| `register-oracle` | `stake: uint` | Register as oracle with STX stake |
| `record-action` | `target-user: principal`, `action-type: uint`, `reason-hash: (buff 32)` | Log a moderation action |
| `validate-action` | `action-id: uint`, `is-valid: bool` | Oracle validates an action |
| `file-appeal` | `action-id: uint`, `reason-hash: (buff 32)` | File appeal against action |
| `vote-on-appeal` | `appeal-id: uint`, `uphold: bool` | Oracle votes on appeal |
| `resolve-appeal` | `appeal-id: uint` | Finalize appeal with sufficient votes |
| `record-bias-data` | `moderator: principal`, `category: (string-ascii 32)`, `was-overturned: bool` | Track bias data (owner only) |
| `deactivate-moderator` | `moderator: principal` | Deactivate moderator (owner only) |
| `reactivate-moderator` | `moderator: principal` | Reactivate moderator (owner only) |

### Read-Only Functions

| Function | Parameters | Returns |
|----------|------------|---------|
| `get-moderator` | `moderator: principal` | Full moderator profile |
| `get-moderator-score` | `moderator: principal` | Composite score only |
| `get-moderator-metrics` | `moderator: principal` | All score components |
| `get-action` | `action-id: uint` | Action details |
| `get-appeal` | `appeal-id: uint` | Appeal details |
| `get-oracle` | `oracle: principal` | Oracle profile |
| `get-bias-data` | `moderator: principal`, `category: (string-ascii 32)` | Bias statistics |
| `has-voted-on-appeal` | `appeal-id: uint`, `oracle: principal` | Boolean vote check |
| `has-validated-action` | `action-id: uint`, `oracle: principal` | Boolean validation check |
| `get-stats` | None | Global contract statistics |
| `is-moderator` | `account: principal` | Check active moderator status |
| `is-oracle` | `account: principal` | Check active oracle status |

## Deployment Guide

### Local Development

```bash
cd ModeratorScore_contract
clarinet console
```

### Testnet Deployment

1. Configure your deployment settings in `settings/Testnet.toml`

2. Deploy to testnet:
```bash
clarinet deployments apply -p testnet
```

### Mainnet Deployment

1. Configure deployment settings in `settings/Mainnet.toml`

2. Ensure sufficient STX for deployment fees

3. Deploy to mainnet:
```bash
clarinet deployments apply -p mainnet
```

### Post-Deployment

After deployment, the deploying address becomes the `CONTRACT-OWNER` with exclusive access to:
- `record-bias-data`
- `deactivate-moderator`
- `reactivate-moderator`

## Security Notes

### Access Control
- The contract owner is set at deployment time and cannot be changed
- Only the contract owner can manage bias data and moderator activation status
- Moderators and oracles can only manage their own registrations

### Stake Security
- Oracle stakes are transferred to the contract upon registration
- The contract does not currently implement stake withdrawal functionality
- Consider implementing a withdrawal mechanism for production use

### Voting Integrity
- Oracles cannot validate their own moderation actions
- Oracles cannot vote on appeals where they are the appellant or the moderator
- Each oracle can only vote once per action/appeal

### Score Manipulation Prevention
- Scores are calculated internally using private functions
- All score updates are triggered by on-chain actions
- Composite scores are weighted averages preventing single-metric manipulation

### Recommended Best Practices
1. Implement multi-signature governance for owner functions
2. Add time-locks for moderator deactivation
3. Consider implementing oracle stake slashing for inaccurate validations
4. Add rate limiting for action recording
5. Implement stake withdrawal with unbonding period for oracles

### Known Limitations
- No mechanism to update scoring weights after deployment
- Oracle stakes are locked without withdrawal function
- No built-in reputation decay for inactive moderators
- Appeal resolution is binary with no partial outcomes

## License

This project is open source. See the LICENSE file for details.

---

Built with Clarity on the Stacks blockchain.
