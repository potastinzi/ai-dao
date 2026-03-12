;; AI Governance DAO
;; A decentralized autonomous organization for federated AI governance
;; Enables community-owned oversight of AI systems through transparent voting

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u101))
(define-constant ERR_INVALID_PROPOSAL (err u102))
(define-constant ERR_ALREADY_VOTED (err u103))
(define-constant ERR_VOTING_ENDED (err u104))
(define-constant ERR_VOTING_NOT_ENDED (err u105))
(define-constant ERR_INSUFFICIENT_STAKE (err u106))
(define-constant ERR_NOT_MEMBER (err u107))
(define-constant ERR_ALREADY_MEMBER (err u108))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u109))
(define-constant ERR_QUORUM_NOT_MET (err u110))
(define-constant ERR_PROPOSAL_EXECUTED (err u111))
(define-constant ERR_INVALID_VOTE (err u112))

;; Governance parameters
(define-constant MINIMUM_STAKE u1000000) ;; 1000 STX in microSTX
(define-constant VOTING_PERIOD u1008) ;; ~7 days in blocks
(define-constant PROPOSAL_FEE u100000000) ;; 100 STX in microSTX
(define-constant QUORUM_THRESHOLD u25) ;; 25% quorum requirement

;; Data Variables
(define-data-var total-members uint u0)
(define-data-var total-voting-power uint u0)
(define-data-var proposal-counter uint u0)
(define-data-var dao-treasury uint u0)

;; Data Maps

;; Member information
(define-map members principal {
    stake: uint,
    voting-power: uint,
    joined-at: uint,
    proposals-created: uint,
    votes-cast: uint,
    is-active: bool
})

;; Proposal structure
(define-map proposals uint {
    proposer: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    category: (string-ascii 50),
    action-type: (string-ascii 50),
    target-amount: uint,
    target-recipient: (optional principal),
    created-at: uint,
    voting-ends-at: uint,
    votes-for: uint,
    votes-against: uint,
    votes-abstain: uint,
    total-votes: uint,
    executed: bool,
    passed: bool,
    quorum-met: bool
})

;; Vote tracking
(define-map votes {proposal-id: uint, voter: principal} {
    vote-choice: uint, ;; 0=against, 1=for, 2=abstain
    voting-power: uint,
    voted-at: uint
})

;; Proposal categories for AI governance
(define-map proposal-categories (string-ascii 50) bool)

;; Member delegation (optional feature)
(define-map delegations principal principal)

;; AI system registry for governance oversight
(define-map ai-systems (string-ascii 100) {
    registered-by: principal,
    status: (string-ascii 20),
    audit-required: bool,
    compliance-score: uint,
    last-reviewed: uint
})

;; Private Functions

;; Calculate voting power based on stake and participation
(define-private (calculate-voting-power (stake uint) (proposals-created uint) (votes-cast uint))
    (let (
        (base-power (/ stake u100000)) ;; 1 power per 0.1 STX
        (participation-bonus (+ proposals-created votes-cast))
        (bonus-multiplier (if (> participation-bonus u10) u12 (+ u10 (/ participation-bonus u5))))
    )
    (/ (* base-power bonus-multiplier) u10))
)

;; Check if proposal meets quorum
(define-private (meets-quorum (total-votes uint) (dao-voting-power uint))
    (>= (* total-votes u100) (* dao-voting-power QUORUM_THRESHOLD))
)

;; Validate proposal category
(define-private (is-valid-category (category (string-ascii 50)))
    (default-to false (map-get? proposal-categories category))
)

;; Get effective voting power (including delegations)
(define-private (get-effective-voting-power (voter principal))
    (match (map-get? members voter)
        member-data (get voting-power member-data)
        u0
    )
)

;; Update member statistics
(define-private (update-member-stats (member principal) (proposals-delta uint) (votes-delta uint))
    (match (map-get? members member)
        member-data
        (let (
            (new-proposals (+ (get proposals-created member-data) proposals-delta))
            (new-votes (+ (get votes-cast member-data) votes-delta))
            (new-voting-power (calculate-voting-power 
                (get stake member-data) 
                new-proposals 
                new-votes
            ))
        )
        (map-set members member
            (merge member-data {
                proposals-created: new-proposals,
                votes-cast: new-votes,
                voting-power: new-voting-power
            })
        )
        true)
        false
    )
)

;; Public Functions

;; Initialize DAO with basic categories
(define-public (initialize-dao)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        (map-set proposal-categories "ai-ethics" true)
        (map-set proposal-categories "ai-audit" true)
        (map-set proposal-categories "policy-change" true)
        (map-set proposal-categories "treasury" true)
        (map-set proposal-categories "governance" true)
        (map-set proposal-categories "compliance" true)
        (ok true)
    )
)

;; Register as DAO member
(define-public (register-member)
    (let (
        (member-exists (is-some (map-get? members tx-sender)))
        (stake-amount MINIMUM_STAKE)
    )
    (asserts! (not member-exists) ERR_ALREADY_MEMBER)
    (try! (stx-transfer? stake-amount tx-sender (as-contract tx-sender)))
    
    (let (
        (initial-voting-power (calculate-voting-power stake-amount u0 u0))
    )
    (map-set members tx-sender {
        stake: stake-amount,
        voting-power: initial-voting-power,
        joined-at: stacks-block-height,
        proposals-created: u0,
        votes-cast: u0,
        is-active: true
    })
    
    (var-set total-members (+ (var-get total-members) u1))
    (var-set total-voting-power (+ (var-get total-voting-power) initial-voting-power))
    (var-set dao-treasury (+ (var-get dao-treasury) stake-amount))
    
    (ok initial-voting-power))
    )
)

;; Increase member stake
(define-public (increase-stake (additional-amount uint))
    (match (map-get? members tx-sender)
        member-data
        (begin
            (try! (stx-transfer? additional-amount tx-sender (as-contract tx-sender)))
            
            (let (
                (new-stake (+ (get stake member-data) additional-amount))
                (new-voting-power (calculate-voting-power 
                    new-stake 
                    (get proposals-created member-data) 
                    (get votes-cast member-data)
                ))
                (old-voting-power (get voting-power member-data))
            )
            (map-set members tx-sender
                (merge member-data {
                    stake: new-stake,
                    voting-power: new-voting-power
                })
            )
            
            (var-set total-voting-power (+ (var-get total-voting-power) (- new-voting-power old-voting-power)))
            (var-set dao-treasury (+ (var-get dao-treasury) additional-amount))
            
            (ok new-voting-power))
        )
        ERR_NOT_MEMBER
    )
)

;; Create governance proposal
(define-public (create-proposal 
    (title (string-ascii 100))
    (description (string-ascii 500))
    (category (string-ascii 50))
    (action-type (string-ascii 50))
    (target-amount uint)
    (target-recipient (optional principal))
)
    (let (
        (proposal-id (+ (var-get proposal-counter) u1))
        (member-data (unwrap! (map-get? members tx-sender) ERR_NOT_MEMBER))
    )
    (asserts! (get is-active member-data) ERR_NOT_AUTHORIZED)
    (asserts! (is-valid-category category) ERR_INVALID_PROPOSAL)
    
    ;; Pay proposal fee
    (try! (stx-transfer? PROPOSAL_FEE tx-sender (as-contract tx-sender)))
    
    (map-set proposals proposal-id {
        proposer: tx-sender,
        title: title,
        description: description,
        category: category,
        action-type: action-type,
        target-amount: target-amount,
        target-recipient: target-recipient,
        created-at: stacks-block-height,
        voting-ends-at: (+ stacks-block-height VOTING_PERIOD),
        votes-for: u0,
        votes-against: u0,
        votes-abstain: u0,
        total-votes: u0,
        executed: false,
        passed: false,
        quorum-met: false
    })
    
    (var-set proposal-counter proposal-id)
    (var-set dao-treasury (+ (var-get dao-treasury) PROPOSAL_FEE))
    
    ;; Update member statistics
    (update-member-stats tx-sender u1 u0)
    
    (ok proposal-id)
    )
)

;; Cast vote on proposal
(define-public (cast-vote (proposal-id uint) (vote-choice uint))
    (let (
        (proposal-data (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
        (member-data (unwrap! (map-get? members tx-sender) ERR_NOT_MEMBER))
        (voting-power (get-effective-voting-power tx-sender))
        (vote-key {proposal-id: proposal-id, voter: tx-sender})
    )
    (asserts! (get is-active member-data) ERR_NOT_AUTHORIZED)
    (asserts! (is-none (map-get? votes vote-key)) ERR_ALREADY_VOTED)
    (asserts! (<= stacks-block-height (get voting-ends-at proposal-data)) ERR_VOTING_ENDED)
    (asserts! (<= vote-choice u2) ERR_INVALID_VOTE) ;; 0, 1, or 2 only
    
    ;; Record the vote
    (map-set votes vote-key {
        vote-choice: vote-choice,
        voting-power: voting-power,
        voted-at: stacks-block-height
    })
    
    ;; Update proposal vote counts
    (let (
        (new-votes-for (if (is-eq vote-choice u1) 
            (+ (get votes-for proposal-data) voting-power) 
            (get votes-for proposal-data)))
        (new-votes-against (if (is-eq vote-choice u0) 
            (+ (get votes-against proposal-data) voting-power) 
            (get votes-against proposal-data)))
        (new-votes-abstain (if (is-eq vote-choice u2) 
            (+ (get votes-abstain proposal-data) voting-power) 
            (get votes-abstain proposal-data)))
        (new-total-votes (+ (get total-votes proposal-data) voting-power))
    )
    
    (map-set proposals proposal-id
        (merge proposal-data {
            votes-for: new-votes-for,
            votes-against: new-votes-against,
            votes-abstain: new-votes-abstain,
            total-votes: new-total-votes
        })
    )
    
    ;; Update member statistics
    (update-member-stats tx-sender u0 u1)
    
    (ok voting-power))
    )
)

;; Execute proposal after voting period
(define-public (execute-proposal (proposal-id uint))
    (let (
        (proposal-data (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
        (total-voting-power-at-time (var-get total-voting-power))
    )
    (asserts! (> stacks-block-height (get voting-ends-at proposal-data)) ERR_VOTING_NOT_ENDED)
    (asserts! (not (get executed proposal-data)) ERR_PROPOSAL_EXECUTED)
    
    (let (
        (quorum-met (meets-quorum (get total-votes proposal-data) total-voting-power-at-time))
        (passed (and quorum-met (> (get votes-for proposal-data) (get votes-against proposal-data))))
    )
    
    ;; Update proposal status
    (map-set proposals proposal-id
        (merge proposal-data {
            executed: true,
            passed: passed,
            quorum-met: quorum-met
        })
    )
    
    ;; Execute if passed (simplified execution for demo)
    (if (and passed (is-eq (get action-type proposal-data) "treasury-transfer"))
        (match (get target-recipient proposal-data)
            recipient
            (if (<= (get target-amount proposal-data) (var-get dao-treasury))
                (begin
                    (try! (as-contract (stx-transfer? (get target-amount proposal-data) tx-sender recipient)))
                    (var-set dao-treasury (- (var-get dao-treasury) (get target-amount proposal-data)))
                    (ok "executed-treasury-transfer")
                )
                (ok "insufficient-treasury-funds")
            )
            (ok "no-recipient-specified")
        )
        (ok (if passed "proposal-passed" "proposal-failed"))
    )
    )
    )
)

;; Register AI system for governance oversight
(define-public (register-ai-system 
    (system-id (string-ascii 100))
    (audit-required bool)
)
    (let (
        (member-data (unwrap! (map-get? members tx-sender) ERR_NOT_MEMBER))
    )
    (asserts! (get is-active member-data) ERR_NOT_AUTHORIZED)
    
    (map-set ai-systems system-id {
        registered-by: tx-sender,
        status: "pending-review",
        audit-required: audit-required,
        compliance-score: u0,
        last-reviewed: stacks-block-height
    })
    
    (ok system-id)
    )
)

;; Read-only functions

(define-read-only (get-member-info (member principal))
    (map-get? members member)
)

(define-read-only (get-proposal-info (proposal-id uint))
    (map-get? proposals proposal-id)
)

(define-read-only (get-vote-info (proposal-id uint) (voter principal))
    (map-get? votes {proposal-id: proposal-id, voter: voter})
)

(define-read-only (get-dao-stats)
    {
        total-members: (var-get total-members),
        total-voting-power: (var-get total-voting-power),
        proposal-counter: (var-get proposal-counter),
        dao-treasury: (var-get dao-treasury)
    }
)

(define-read-only (get-ai-system-info (system-id (string-ascii 100)))
    (map-get? ai-systems system-id)
)

(define-read-only (is-member (account principal))
    (is-some (map-get? members account))
)

(define-read-only (get-proposal-result (proposal-id uint))
    (match (map-get? proposals proposal-id)
        proposal-data
        (ok {
            executed: (get executed proposal-data),
            passed: (get passed proposal-data),
            quorum-met: (get quorum-met proposal-data),
            votes-for: (get votes-for proposal-data),
            votes-against: (get votes-against proposal-data),
            votes-abstain: (get votes-abstain proposal-data),
            total-votes: (get total-votes proposal-data)
        })
        ERR_PROPOSAL_NOT_FOUND
    )
)
