;; Voter Turnout Rewards System
;; A blockchain-based platform that encourages civic participation through token incentives

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-election (err u103))
(define-constant err-election-not-active (err u104))
(define-constant err-already-voted (err u105))
(define-constant err-not-verified (err u106))
(define-constant err-insufficient-funds (err u107))
(define-constant err-invalid-params (err u108))
(define-constant err-election-ended (err u109))
(define-constant err-election-not-ended (err u110))

;; Data Variables
(define-data-var election-id-nonce uint u0)
(define-data-var total-rewards-distributed uint u0)
(define-data-var total-voters-registered uint u0)
(define-data-var total-votes-cast uint u0)
(define-data-var reward-pool-balance uint u0)
(define-data-var base-reward-amount uint u100)
(define-data-var max-streak-bonus uint u50)
(define-data-var streak-bonus-increment uint u10)

;; Data Maps

;; Election data structure
(define-map elections
  { election-id: uint }
  {
    name: (string-ascii 100),
    description: (string-ascii 500),
    start-block: uint,
    end-block: uint,
    reward-amount: uint,
    election-type: (string-ascii 50),
    is-active: bool,
    is-ended: bool,
    total-participants: uint,
    created-by: principal,
    created-at: uint
  }
)

;; Voter registry
(define-map voter-registry
  { voter: principal }
  {
    is-verified: bool,
    registration-date: uint,
    total-elections-participated: uint,
    total-rewards-earned: uint,
    current-streak: uint,
    last-voted-election-id: uint
  }
)

;; Participation records
(define-map participation-records
  { voter: principal, election-id: uint }
  {
    voted-at-block: uint,
    reward-claimed: uint,
    streak-bonus-applied: uint
  }
)

;; Election statistics
(define-map election-stats
  { election-id: uint }
  {
    total-votes: uint,
    total-rewards-paid: uint,
    average-reward: uint,
    turnout-rate: uint
  }
)

;; Voter streak tracking
(define-map voter-streaks
  { voter: principal }
  {
    consecutive-elections: uint,
    last-election-participated: uint,
    longest-streak: uint
  }
)

;; Private Functions

;; Calculate reward with streak bonus
(define-private (calculate-reward-with-bonus (base-reward uint) (streak uint))
  (let
    (
      (bonus-percentage (if (> streak u0)
        (if (> (* streak (var-get streak-bonus-increment)) (var-get max-streak-bonus))
          (var-get max-streak-bonus)
          (* streak (var-get streak-bonus-increment))
        )
        u0
      ))
      (bonus-amount (/ (* base-reward bonus-percentage) u100))
    )
    (+ base-reward bonus-amount)
  )
)

;; Update voter streak
(define-private (update-voter-streak (voter principal) (election-id uint))
  (let
    (
      (current-streak-data (default-to 
        { consecutive-elections: u0, last-election-participated: u0, longest-streak: u0 }
        (map-get? voter-streaks { voter: voter })
      ))
      (last-election (get last-election-participated current-streak-data))
      (current-consecutive (get consecutive-elections current-streak-data))
      (new-consecutive (if (is-eq (+ last-election u1) election-id)
        (+ current-consecutive u1)
        u1
      ))
      (new-longest (if (> new-consecutive (get longest-streak current-streak-data))
        new-consecutive
        (get longest-streak current-streak-data)
      ))
    )
    (map-set voter-streaks
      { voter: voter }
      {
        consecutive-elections: new-consecutive,
        last-election-participated: election-id,
        longest-streak: new-longest
      }
    )
    new-consecutive
  )
)

;; Update election statistics
(define-private (update-election-stats (election-id uint) (reward uint))
  (let
    (
      (current-stats (default-to
        { total-votes: u0, total-rewards-paid: u0, average-reward: u0, turnout-rate: u0 }
        (map-get? election-stats { election-id: election-id })
      ))
      (new-total-votes (+ (get total-votes current-stats) u1))
      (new-total-rewards (+ (get total-rewards-paid current-stats) reward))
      (new-average (/ new-total-rewards new-total-votes))
    )
    (map-set election-stats
      { election-id: election-id }
      {
        total-votes: new-total-votes,
        total-rewards-paid: new-total-rewards,
        average-reward: new-average,
        turnout-rate: u0
      }
    )
    true
  )
)

;; Public Functions - Administrative

;; Create a new election
(define-public (create-election 
  (name (string-ascii 100))
  (description (string-ascii 500))
  (start-block uint)
  (end-block uint)
  (reward-amount uint)
  (election-type (string-ascii 50)))
  (let
    (
      (new-election-id (+ (var-get election-id-nonce) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> end-block start-block) err-invalid-params)
    (asserts! (> reward-amount u0) err-invalid-params)
    
    (map-set elections
      { election-id: new-election-id }
      {
        name: name,
        description: description,
        start-block: start-block,
        end-block: end-block,
        reward-amount: reward-amount,
        election-type: election-type,
        is-active: true,
        is-ended: false,
        total-participants: u0,
        created-by: tx-sender,
        created-at: stacks-block-height
      }
    )
    
    (var-set election-id-nonce new-election-id)
    (ok new-election-id)
  )
)

;; End an election
(define-public (end-election (election-id uint))
  (let
    (
      (election (unwrap! (map-get? elections { election-id: election-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (get is-active election) err-election-not-active)
    (asserts! (>= stacks-block-height (get end-block election)) err-election-not-ended)
    
    (map-set elections
      { election-id: election-id }
      (merge election { is-active: false, is-ended: true })
    )
    (ok true)
  )
)

;; Register a verified voter
(define-public (register-voter (voter principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? voter-registry { voter: voter })) err-already-exists)
    
    (map-set voter-registry
      { voter: voter }
      {
        is-verified: true,
        registration-date: stacks-block-height,
        total-elections-participated: u0,
        total-rewards-earned: u0,
        current-streak: u0,
        last-voted-election-id: u0
      }
    )
    
    (var-set total-voters-registered (+ (var-get total-voters-registered) u1))
    (ok true)
  )
)

;; Batch register multiple voters
(define-public (batch-register-voters (voters (list 50 principal)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map register-voter-internal voters))
  )
)

(define-private (register-voter-internal (voter principal))
  (begin
    (map-set voter-registry
      { voter: voter }
      {
        is-verified: true,
        registration-date: stacks-block-height,
        total-elections-participated: u0,
        total-rewards-earned: u0,
        current-streak: u0,
        last-voted-election-id: u0
      }
    )
    (var-set total-voters-registered (+ (var-get total-voters-registered) u1))
    true
  )
)

;; Fund the reward pool
(define-public (fund-reward-pool (amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> amount u0) err-invalid-params)
    (var-set reward-pool-balance (+ (var-get reward-pool-balance) amount))
    (ok true)
  )
)

;; Update base reward amount
(define-public (set-base-reward (new-amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-amount u0) err-invalid-params)
    (var-set base-reward-amount new-amount)
    (ok true)
  )
)

;; Cancel an election
(define-public (cancel-election (election-id uint))
  (let
    (
      (election (unwrap! (map-get? elections { election-id: election-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (get is-active election) err-election-not-active)
    
    (map-set elections
      { election-id: election-id }
      (merge election { is-active: false })
    )
    (ok true)
  )
)

;; Public Functions - Voter Actions

;; Claim voting reward
(define-public (claim-voting-reward (election-id uint))
  (let
    (
      (election (unwrap! (map-get? elections { election-id: election-id }) err-not-found))
      (voter-data (unwrap! (map-get? voter-registry { voter: tx-sender }) err-not-verified))
      (current-block stacks-block-height)
    )
    ;; Verify election is active and within voting period
    (asserts! (get is-active election) err-election-not-active)
    (asserts! (>= current-block (get start-block election)) err-invalid-election)
    (asserts! (<= current-block (get end-block election)) err-election-ended)
    
    ;; Verify voter is registered and verified
    (asserts! (get is-verified voter-data) err-not-verified)
    
    ;; Check if already voted in this election
    (asserts! (is-none (map-get? participation-records 
      { voter: tx-sender, election-id: election-id })) err-already-voted)
    
    ;; Calculate reward with streak bonus
    (let
      (
        (base-reward (get reward-amount election))
        (current-streak (update-voter-streak tx-sender election-id))
        (total-reward (calculate-reward-with-bonus base-reward current-streak))
      )
      ;; Check sufficient funds
      (asserts! (>= (var-get reward-pool-balance) total-reward) err-insufficient-funds)
      
      ;; Record participation
      (map-set participation-records
        { voter: tx-sender, election-id: election-id }
        {
          voted-at-block: current-block,
          reward-claimed: total-reward,
          streak-bonus-applied: (- total-reward base-reward)
        }
      )
      
      ;; Update voter stats
      (map-set voter-registry
        { voter: tx-sender }
        (merge voter-data {
          total-elections-participated: (+ (get total-elections-participated voter-data) u1),
          total-rewards-earned: (+ (get total-rewards-earned voter-data) total-reward),
          last-voted-election-id: election-id,
          current-streak: current-streak
        })
      )
      
      ;; Update election stats
      (map-set elections
        { election-id: election-id }
        (merge election {
          total-participants: (+ (get total-participants election) u1)
        })
      )
      
      ;; Update global counters
      (var-set reward-pool-balance (- (var-get reward-pool-balance) total-reward))
      (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) total-reward))
      (var-set total-votes-cast (+ (var-get total-votes-cast) u1))
      
      ;; Update election statistics
      (update-election-stats election-id total-reward)
      
      (ok total-reward)
    )
  )
)

;; Read-only Functions

;; Get election details
(define-read-only (get-election (election-id uint))
  (map-get? elections { election-id: election-id })
)

;; Get voter information
(define-read-only (get-voter-info (voter principal))
  (map-get? voter-registry { voter: voter })
)

;; Get participation record
(define-read-only (get-participation-record (voter principal) (election-id uint))
  (map-get? participation-records { voter: voter, election-id: election-id })
)

;; Get voter streak information
(define-read-only (get-voter-streak (voter principal))
  (map-get? voter-streaks { voter: voter })
)

;; Get election statistics
(define-read-only (get-election-stats (election-id uint))
  (map-get? election-stats { election-id: election-id })
)

;; Check if voter is eligible for election
(define-read-only (is-eligible-to-vote (voter principal) (election-id uint))
  (let
    (
      (voter-data (map-get? voter-registry { voter: voter }))
      (election (map-get? elections { election-id: election-id }))
      (participation (map-get? participation-records { voter: voter, election-id: election-id }))
    )
    (and
      (is-some voter-data)
      (is-some election)
      (is-none participation)
      (get is-verified (unwrap! voter-data false))
      (get is-active (unwrap! election false))
    )
  )
)

;; Get current election ID
(define-read-only (get-current-election-id)
  (ok (var-get election-id-nonce))
)

;; Get total rewards distributed
(define-read-only (get-total-rewards-distributed)
  (ok (var-get total-rewards-distributed))
)

;; Get total voters registered
(define-read-only (get-total-voters-registered)
  (ok (var-get total-voters-registered))
)

;; Get total votes cast
(define-read-only (get-total-votes-cast)
  (ok (var-get total-votes-cast))
)

;; Get reward pool balance
(define-read-only (get-reward-pool-balance)
  (ok (var-get reward-pool-balance))
)

;; Get base reward amount
(define-read-only (get-base-reward-amount)
  (ok (var-get base-reward-amount))
)

;; Calculate potential reward for voter
(define-read-only (calculate-potential-reward (voter principal) (election-id uint))
  (let
    (
      (election (unwrap! (map-get? elections { election-id: election-id }) err-not-found))
      (streak-data (default-to
        { consecutive-elections: u0, last-election-participated: u0, longest-streak: u0 }
        (map-get? voter-streaks { voter: voter })
      ))
      (base-reward (get reward-amount election))
      (streak (get consecutive-elections streak-data))
    )
    (ok (calculate-reward-with-bonus base-reward streak))
  )
)

;; Get system statistics
(define-read-only (get-system-stats)
  (ok {
    total-elections: (var-get election-id-nonce),
    total-voters: (var-get total-voters-registered),
    total-votes: (var-get total-votes-cast),
    total-rewards: (var-get total-rewards-distributed),
    pool-balance: (var-get reward-pool-balance),
    base-reward: (var-get base-reward-amount)
  })
)

;; Check if election is active
(define-read-only (is-election-active (election-id uint))
  (match (map-get? elections { election-id: election-id })
    election (ok (and 
      (get is-active election)
      (>= stacks-block-height (get start-block election))
      (<= stacks-block-height (get end-block election))
    ))
    err-not-found
  )
)

;; Get voter participation count
(define-read-only (get-voter-participation-count (voter principal))
  (match (map-get? voter-registry { voter: voter })
    voter-data (ok (get total-elections-participated voter-data))
    err-not-found
  )
)

;; Get contract owner
(define-read-only (get-contract-owner)
  (ok contract-owner)
)

;; title: voter-turnout-rewards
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

