;; title: ModeratorScore
;; version: 1.0.0
;; summary: Community moderation reputation contract
;; description: Measures moderation effectiveness, bias metrics, and appeal rates
;;              with community-validated scoring oracles

;; ========================================
;; CONSTANTS
;; ========================================

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-MODERATOR-NOT-FOUND (err u101))
(define-constant ERR-ALREADY-REGISTERED (err u102))
(define-constant ERR-INVALID-SCORE (err u103))
(define-constant ERR-ACTION-NOT-FOUND (err u104))
(define-constant ERR-ALREADY-VOTED (err u105))
(define-constant ERR-ORACLE-NOT-FOUND (err u106))
(define-constant ERR-APPEAL-NOT-FOUND (err u107))
(define-constant ERR-INVALID-STATUS (err u108))
(define-constant ERR-SELF-VOTE-NOT-ALLOWED (err u109))
(define-constant ERR-INSUFFICIENT-STAKE (err u110))
(define-constant ERR-APPEAL-ALREADY-RESOLVED (err u111))

;; Action types
(define-constant ACTION-TYPE-WARNING u1)
(define-constant ACTION-TYPE-MUTE u2)
(define-constant ACTION-TYPE-BAN u3)
(define-constant ACTION-TYPE-CONTENT-REMOVAL u4)

;; Appeal status
(define-constant APPEAL-STATUS-PENDING u0)
(define-constant APPEAL-STATUS-UPHELD u1)
(define-constant APPEAL-STATUS-OVERTURNED u2)

;; Scoring weights (basis points, 10000 = 100%)
(define-constant WEIGHT-EFFECTIVENESS u4000)  ;; 40%
(define-constant WEIGHT-BIAS u3000)           ;; 30%
(define-constant WEIGHT-APPEAL-RATE u3000)    ;; 30%

;; Thresholds
(define-constant MIN-ORACLE-STAKE u1000000)   ;; Minimum stake to become oracle (1 STX)
(define-constant MIN-VOTES-FOR-VALIDATION u3)  ;; Minimum oracle votes to validate
(define-constant MAX-SCORE u10000)             ;; Maximum score (100.00%)

;; Contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; ========================================
;; DATA VARIABLES
;; ========================================

(define-data-var moderator-count uint u0)
(define-data-var action-count uint u0)
(define-data-var appeal-count uint u0)
(define-data-var oracle-count uint u0)

;; ========================================
;; DATA MAPS
;; ========================================

;; Moderator profile and statistics
(define-map moderators
    principal
    {
        registered-at: uint,
        total-actions: uint,
        successful-actions: uint,
        overturned-actions: uint,
        warnings-issued: uint,
        mutes-issued: uint,
        bans-issued: uint,
        content-removals: uint,
        effectiveness-score: uint,
        bias-score: uint,
        appeal-rate: uint,
        composite-score: uint,
        is-active: bool
    }
)

;; Moderation actions log
(define-map moderation-actions
    uint
    {
        moderator: principal,
        target-user: principal,
        action-type: uint,
        timestamp: uint,
        reason-hash: (buff 32),
        is-validated: bool,
        validation-score: uint,
        appeal-id: (optional uint)
    }
)

;; Appeals against moderation actions
(define-map appeals
    uint
    {
        action-id: uint,
        appellant: principal,
        moderator: principal,
        filed-at: uint,
        reason-hash: (buff 32),
        status: uint,
        votes-uphold: uint,
        votes-overturn: uint,
        resolved-at: (optional uint)
    }
)

;; Oracle validators (community members who validate moderation)
(define-map oracles
    principal
    {
        registered-at: uint,
        stake-amount: uint,
        validations-count: uint,
        accuracy-score: uint,
        is-active: bool
    }
)

;; Oracle votes on appeals
(define-map oracle-votes
    { appeal-id: uint, oracle: principal }
    {
        vote: bool,  ;; true = uphold, false = overturn
        voted-at: uint
    }
)

;; Track oracle votes on actions for validation
(define-map action-validations
    { action-id: uint, oracle: principal }
    {
        is-valid: bool,
        voted-at: uint
    }
)

;; Bias tracking per category (moderator -> target category -> stats)
(define-map bias-tracking
    { moderator: principal, category: (string-ascii 32) }
    {
        actions-count: uint,
        overturned-count: uint
    }
)

;; ========================================
;; PRIVATE FUNCTIONS
;; ========================================

;; Calculate effectiveness score based on successful vs overturned actions
(define-private (calculate-effectiveness (successful uint) (total uint))
    (if (is-eq total u0)
        u5000  ;; Default 50% for new moderators
        (/ (* successful MAX-SCORE) total)
    )
)

;; Calculate bias score (lower is better - less bias)
(define-private (calculate-bias-score (overturned uint) (total uint))
    (if (is-eq total u0)
        u10000  ;; Perfect score for new moderators
        (- MAX-SCORE (/ (* overturned MAX-SCORE) total))
    )
)

;; Calculate appeal rate (lower appeals = better score)
(define-private (calculate-appeal-rate (appeals-count uint) (total-actions uint))
    (if (is-eq total-actions u0)
        u10000  ;; Perfect score for new moderators
        (- MAX-SCORE (/ (* appeals-count MAX-SCORE) total-actions))
    )
)

;; Calculate composite score from all metrics
(define-private (calculate-composite-score (effectiveness uint) (bias uint) (appeal-rate uint))
    (/ (+ (+ (* effectiveness WEIGHT-EFFECTIVENESS)
             (* bias WEIGHT-BIAS))
          (* appeal-rate WEIGHT-APPEAL-RATE))
       u10000)
)

;; Update moderator scores
(define-private (update-moderator-scores (moderator principal))
    (match (map-get? moderators moderator)
        mod-data
        (let (
            (effectiveness (calculate-effectiveness
                (get successful-actions mod-data)
                (get total-actions mod-data)))
            (bias (calculate-bias-score
                (get overturned-actions mod-data)
                (get total-actions mod-data)))
            (appeal-rate-score (calculate-appeal-rate
                (- (get total-actions mod-data) (get successful-actions mod-data))
                (get total-actions mod-data)))
        )
            (map-set moderators moderator
                (merge mod-data {
                    effectiveness-score: effectiveness,
                    bias-score: bias,
                    appeal-rate: appeal-rate-score,
                    composite-score: (calculate-composite-score effectiveness bias appeal-rate-score)
                })
            )
            true
        )
        true
    )
)

;; Increment action type counter
(define-private (increment-action-type (mod-data {
        registered-at: uint,
        total-actions: uint,
        successful-actions: uint,
        overturned-actions: uint,
        warnings-issued: uint,
        mutes-issued: uint,
        bans-issued: uint,
        content-removals: uint,
        effectiveness-score: uint,
        bias-score: uint,
        appeal-rate: uint,
        composite-score: uint,
        is-active: bool
    }) (action-type uint))
    (if (is-eq action-type ACTION-TYPE-WARNING)
        (merge mod-data { warnings-issued: (+ (get warnings-issued mod-data) u1) })
        (if (is-eq action-type ACTION-TYPE-MUTE)
            (merge mod-data { mutes-issued: (+ (get mutes-issued mod-data) u1) })
            (if (is-eq action-type ACTION-TYPE-BAN)
                (merge mod-data { bans-issued: (+ (get bans-issued mod-data) u1) })
                (merge mod-data { content-removals: (+ (get content-removals mod-data) u1) })
            )
        )
    )
)

;; ========================================
;; PUBLIC FUNCTIONS
;; ========================================

;; Register as a moderator
(define-public (register-moderator)
    (let (
        (caller tx-sender)
    )
        (asserts! (is-none (map-get? moderators caller)) ERR-ALREADY-REGISTERED)
        (map-set moderators caller {
            registered-at: stacks-block-height,
            total-actions: u0,
            successful-actions: u0,
            overturned-actions: u0,
            warnings-issued: u0,
            mutes-issued: u0,
            bans-issued: u0,
            content-removals: u0,
            effectiveness-score: u5000,
            bias-score: u10000,
            appeal-rate: u10000,
            composite-score: u7500,
            is-active: true
        })
        (var-set moderator-count (+ (var-get moderator-count) u1))
        (ok true)
    )
)

;; Register as an oracle validator (requires staking)
(define-public (register-oracle (stake uint))
    (let (
        (caller tx-sender)
    )
        (asserts! (is-none (map-get? oracles caller)) ERR-ALREADY-REGISTERED)
        (asserts! (>= stake MIN-ORACLE-STAKE) ERR-INSUFFICIENT-STAKE)

        ;; Transfer stake to contract
        (try! (stx-transfer? stake caller (as-contract tx-sender)))

        (map-set oracles caller {
            registered-at: stacks-block-height,
            stake-amount: stake,
            validations-count: u0,
            accuracy-score: u5000,
            is-active: true
        })
        (var-set oracle-count (+ (var-get oracle-count) u1))
        (ok true)
    )
)

;; Record a moderation action
(define-public (record-action (target-user principal) (action-type uint) (reason-hash (buff 32)))
    (let (
        (caller tx-sender)
        (action-id (var-get action-count))
    )
        (asserts! (is-some (map-get? moderators caller)) ERR-MODERATOR-NOT-FOUND)
        (asserts! (and (>= action-type ACTION-TYPE-WARNING) (<= action-type ACTION-TYPE-CONTENT-REMOVAL)) ERR-INVALID-STATUS)

        (match (map-get? moderators caller)
            mod-data
            (begin
                ;; Record the action
                (map-set moderation-actions action-id {
                    moderator: caller,
                    target-user: target-user,
                    action-type: action-type,
                    timestamp: stacks-block-height,
                    reason-hash: reason-hash,
                    is-validated: false,
                    validation-score: u0,
                    appeal-id: none
                })

                ;; Update moderator stats
                (map-set moderators caller
                    (merge (increment-action-type mod-data action-type) {
                        total-actions: (+ (get total-actions mod-data) u1),
                        successful-actions: (+ (get successful-actions mod-data) u1)
                    })
                )

                (var-set action-count (+ action-id u1))
                (update-moderator-scores caller)
                (ok action-id)
            )
            ERR-MODERATOR-NOT-FOUND
        )
    )
)

;; Oracle validates a moderation action
(define-public (validate-action (action-id uint) (is-valid bool))
    (let (
        (caller tx-sender)
    )
        (asserts! (is-some (map-get? oracles caller)) ERR-ORACLE-NOT-FOUND)
        (asserts! (is-some (map-get? moderation-actions action-id)) ERR-ACTION-NOT-FOUND)
        (asserts! (is-none (map-get? action-validations { action-id: action-id, oracle: caller })) ERR-ALREADY-VOTED)

        (match (map-get? moderation-actions action-id)
            action-data
            (begin
                ;; Cannot validate own actions
                (asserts! (not (is-eq (get moderator action-data) caller)) ERR-SELF-VOTE-NOT-ALLOWED)

                ;; Record validation vote
                (map-set action-validations { action-id: action-id, oracle: caller } {
                    is-valid: is-valid,
                    voted-at: stacks-block-height
                })

                ;; Update oracle stats
                (match (map-get? oracles caller)
                    oracle-data
                    (map-set oracles caller
                        (merge oracle-data { validations-count: (+ (get validations-count oracle-data) u1) })
                    )
                    false
                )

                (ok true)
            )
            ERR-ACTION-NOT-FOUND
        )
    )
)

;; File an appeal against a moderation action
(define-public (file-appeal (action-id uint) (reason-hash (buff 32)))
    (let (
        (caller tx-sender)
        (appeal-id (var-get appeal-count))
    )
        (asserts! (is-some (map-get? moderation-actions action-id)) ERR-ACTION-NOT-FOUND)

        (match (map-get? moderation-actions action-id)
            action-data
            (begin
                ;; Only the target user can appeal
                (asserts! (is-eq (get target-user action-data) caller) ERR-NOT-AUTHORIZED)
                ;; Cannot appeal already appealed actions
                (asserts! (is-none (get appeal-id action-data)) ERR-ALREADY-VOTED)

                ;; Create appeal
                (map-set appeals appeal-id {
                    action-id: action-id,
                    appellant: caller,
                    moderator: (get moderator action-data),
                    filed-at: stacks-block-height,
                    reason-hash: reason-hash,
                    status: APPEAL-STATUS-PENDING,
                    votes-uphold: u0,
                    votes-overturn: u0,
                    resolved-at: none
                })

                ;; Link appeal to action
                (map-set moderation-actions action-id
                    (merge action-data { appeal-id: (some appeal-id) })
                )

                (var-set appeal-count (+ appeal-id u1))
                (ok appeal-id)
            )
            ERR-ACTION-NOT-FOUND
        )
    )
)

;; Oracle votes on an appeal
(define-public (vote-on-appeal (appeal-id uint) (uphold bool))
    (let (
        (caller tx-sender)
    )
        (asserts! (is-some (map-get? oracles caller)) ERR-ORACLE-NOT-FOUND)
        (asserts! (is-some (map-get? appeals appeal-id)) ERR-APPEAL-NOT-FOUND)
        (asserts! (is-none (map-get? oracle-votes { appeal-id: appeal-id, oracle: caller })) ERR-ALREADY-VOTED)

        (match (map-get? appeals appeal-id)
            appeal-data
            (begin
                ;; Cannot vote on resolved appeals
                (asserts! (is-eq (get status appeal-data) APPEAL-STATUS-PENDING) ERR-APPEAL-ALREADY-RESOLVED)
                ;; Cannot vote on own appeals or as the moderator
                (asserts! (not (is-eq (get appellant appeal-data) caller)) ERR-SELF-VOTE-NOT-ALLOWED)
                (asserts! (not (is-eq (get moderator appeal-data) caller)) ERR-SELF-VOTE-NOT-ALLOWED)

                ;; Record vote
                (map-set oracle-votes { appeal-id: appeal-id, oracle: caller } {
                    vote: uphold,
                    voted-at: stacks-block-height
                })

                ;; Update appeal vote counts
                (map-set appeals appeal-id
                    (merge appeal-data {
                        votes-uphold: (if uphold (+ (get votes-uphold appeal-data) u1) (get votes-uphold appeal-data)),
                        votes-overturn: (if uphold (get votes-overturn appeal-data) (+ (get votes-overturn appeal-data) u1))
                    })
                )

                (ok true)
            )
            ERR-APPEAL-NOT-FOUND
        )
    )
)

;; Resolve an appeal (can be called by anyone when enough votes are in)
(define-public (resolve-appeal (appeal-id uint))
    (match (map-get? appeals appeal-id)
        appeal-data
        (begin
            ;; Must be pending
            (asserts! (is-eq (get status appeal-data) APPEAL-STATUS-PENDING) ERR-APPEAL-ALREADY-RESOLVED)
            ;; Must have minimum votes
            (asserts! (>= (+ (get votes-uphold appeal-data) (get votes-overturn appeal-data)) MIN-VOTES-FOR-VALIDATION) ERR-INVALID-STATUS)

            (let (
                (is-upheld (> (get votes-uphold appeal-data) (get votes-overturn appeal-data)))
                (new-status (if (> (get votes-uphold appeal-data) (get votes-overturn appeal-data))
                    APPEAL-STATUS-UPHELD
                    APPEAL-STATUS-OVERTURNED))
                (moderator (get moderator appeal-data))
            )
                ;; Update appeal status
                (map-set appeals appeal-id
                    (merge appeal-data {
                        status: new-status,
                        resolved-at: (some stacks-block-height)
                    })
                )

                ;; Update moderator stats if overturned
                (if (not is-upheld)
                    (match (map-get? moderators moderator)
                        mod-data
                        (begin
                            (map-set moderators moderator
                                (merge mod-data {
                                    overturned-actions: (+ (get overturned-actions mod-data) u1),
                                    successful-actions: (- (get successful-actions mod-data) u1)
                                })
                            )
                            (update-moderator-scores moderator)
                        )
                        false
                    )
                    false
                )

                (ok new-status)
            )
        )
        ERR-APPEAL-NOT-FOUND
    )
)

;; Track bias for a specific category
(define-public (record-bias-data (moderator principal) (category (string-ascii 32)) (was-overturned bool))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (asserts! (is-some (map-get? moderators moderator)) ERR-MODERATOR-NOT-FOUND)

        (match (map-get? bias-tracking { moderator: moderator, category: category })
            existing
            (map-set bias-tracking { moderator: moderator, category: category } {
                actions-count: (+ (get actions-count existing) u1),
                overturned-count: (if was-overturned
                    (+ (get overturned-count existing) u1)
                    (get overturned-count existing))
            })
            (map-set bias-tracking { moderator: moderator, category: category } {
                actions-count: u1,
                overturned-count: (if was-overturned u1 u0)
            })
        )
        (ok true)
    )
)

;; Deactivate a moderator (owner only)
(define-public (deactivate-moderator (moderator principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (match (map-get? moderators moderator)
            mod-data
            (begin
                (map-set moderators moderator (merge mod-data { is-active: false }))
                (ok true)
            )
            ERR-MODERATOR-NOT-FOUND
        )
    )
)

;; Reactivate a moderator (owner only)
(define-public (reactivate-moderator (moderator principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (match (map-get? moderators moderator)
            mod-data
            (begin
                (map-set moderators moderator (merge mod-data { is-active: true }))
                (ok true)
            )
            ERR-MODERATOR-NOT-FOUND
        )
    )
)

;; ========================================
;; READ-ONLY FUNCTIONS
;; ========================================

;; Get moderator profile
(define-read-only (get-moderator (moderator principal))
    (map-get? moderators moderator)
)

;; Get moderator composite score
(define-read-only (get-moderator-score (moderator principal))
    (match (map-get? moderators moderator)
        mod-data (some (get composite-score mod-data))
        none
    )
)

;; Get moderator effectiveness breakdown
(define-read-only (get-moderator-metrics (moderator principal))
    (match (map-get? moderators moderator)
        mod-data (some {
            effectiveness: (get effectiveness-score mod-data),
            bias: (get bias-score mod-data),
            appeal-rate: (get appeal-rate mod-data),
            composite: (get composite-score mod-data)
        })
        none
    )
)

;; Get moderation action details
(define-read-only (get-action (action-id uint))
    (map-get? moderation-actions action-id)
)

;; Get appeal details
(define-read-only (get-appeal (appeal-id uint))
    (map-get? appeals appeal-id)
)

;; Get oracle profile
(define-read-only (get-oracle (oracle principal))
    (map-get? oracles oracle)
)

;; Get bias data for a moderator in a category
(define-read-only (get-bias-data (moderator principal) (category (string-ascii 32)))
    (map-get? bias-tracking { moderator: moderator, category: category })
)

;; Check if an oracle has voted on an appeal
(define-read-only (has-voted-on-appeal (appeal-id uint) (oracle principal))
    (is-some (map-get? oracle-votes { appeal-id: appeal-id, oracle: oracle }))
)

;; Check if an oracle has validated an action
(define-read-only (has-validated-action (action-id uint) (oracle principal))
    (is-some (map-get? action-validations { action-id: action-id, oracle: oracle }))
)

;; Get total counts
(define-read-only (get-stats)
    {
        total-moderators: (var-get moderator-count),
        total-actions: (var-get action-count),
        total-appeals: (var-get appeal-count),
        total-oracles: (var-get oracle-count)
    }
)

;; Check if principal is a registered moderator
(define-read-only (is-moderator (account principal))
    (match (map-get? moderators account)
        mod-data (get is-active mod-data)
        false
    )
)

;; Check if principal is a registered oracle
(define-read-only (is-oracle (account principal))
    (match (map-get? oracles account)
        oracle-data (get is-active oracle-data)
        false
    )
)
