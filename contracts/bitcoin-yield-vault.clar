;; Title: Bitcoin Yield Vault - sBTC Staking Protocol
;;
;; Summary: A sophisticated DeFi vault that enables Bitcoin holders to earn yield
;;          on their sBTC holdings through secure, time-locked staking mechanisms
;;          with automated reward distribution and emergency safeguards.
;;
;; Description: The Bitcoin Yield Vault revolutionizes Bitcoin DeFi by providing
;;              a trustless, secure platform for sBTC yield generation. Users can
;;              deposit synthetic Bitcoin (sBTC) and earn competitive yields through
;;              an automated reward system. The protocol features timelocked admin
;;              controls, emergency withdrawal mechanisms, and transparent reward
;;              calculations based on deposit duration and vault performance.
;;
;;              Key Features:
;;              - Automated yield distribution with configurable rates
;;              - Time-locked administrative controls for security
;;              - Emergency withdrawal system for crisis management
;;              - Real-time reward calculation and claiming
;;              - Deposit limits and overflow protection
;;              - Comprehensive event logging for transparency
;;              - Multi-signature compatible admin functions
;;

;; CONSTANTS

;; Error Constants
(define-constant ERR_NOT_OWNER u100)
(define-constant ERR_INSUFFICIENT_BALANCE u101)
(define-constant ERR_INSUFFICIENT_VAULT_FUNDS u102)
(define-constant ERR_UNAUTHORIZED u103)
(define-constant ERR_DEPOSIT_FAILED u104)
(define-constant ERR_WITHDRAW_FAILED u105)
(define-constant ERR_DEPOSIT_LIMIT_REACHED u106)
(define-constant ERR_INVALID_YIELD_RATE u107)
(define-constant ERR_INVALID_TOKEN_CONTRACT u108)
(define-constant ERR_INVALID_DEPOSIT_LIMIT u109)
(define-constant ERR_EMERGENCY_MODE_ACTIVE u110)
(define-constant ERR_TIMELOCK_NOT_EXPIRED u111)

;; Protocol Constants
(define-constant MIN_DEPOSIT_LIMIT u1000000)      ;; 0.01 sBTC (8 decimals)
(define-constant MAX_DEPOSIT_LIMIT u100000000000) ;; 1,000 sBTC (8 decimals)
(define-constant MAX_YIELD_RATE u1000)            ;; 10% max yield rate (basis points)
(define-constant BLOCKS_PER_DAY u144)             ;; ~24 hours (10min blocks)
(define-constant PRECISION_FACTOR u100000)        ;; For precise calculations

;;   STATE VARIABLES

;; Core Protocol Variables
(define-data-var yield-rate uint u50)                    ;; 0.5% yield (basis points)
(define-data-var last-yield-distribution uint u0)        ;; Last distribution block
(define-data-var yield-period uint BLOCKS_PER_DAY)       ;; Distribution period
(define-data-var vault-admin principal tx-sender)        ;; Protocol administrator
(define-data-var global-accumulator uint u0)             ;; Global yield accumulator
(define-data-var next-event-id uint u0)                  ;; Event tracking ID

;; Security & Configuration
(define-data-var token-contract-address principal 'ST1F7QA2MDF17S807EPA36TSS8AMEFY4KA9TVGWXT.sbtc-token)
(define-data-var emergency-mode bool false)              ;; Emergency shutdown flag
(define-data-var admin-actions-timelock uint BLOCKS_PER_DAY) ;; 24hr admin timelock
(define-data-var max-deposit-limit uint u1000000000)     ;; Per-user deposit cap
(define-data-var protocol-paused bool false)             ;; Protocol pause state

;; DATA MAPS

;; User Deposit Tracking
(define-map user-deposits principal uint)
(define-map last-deposit-block principal uint)
(define-map user-rewards principal uint)
(define-map user-total-claimed principal uint)

;; Administrative Controls
(define-map pending-admin-actions
  { action: (string-ascii 20), param: uint }
  { scheduled-at: uint, executed: bool }
)

;; Protocol Statistics
(define-map daily-stats
  uint ;; day (block-height / BLOCKS_PER_DAY)
  { total-deposits: uint, total-rewards: uint, active-users: uint }
)

;;  READ-ONLY FUNCTIONS

;; Get user's current deposit balance
(define-read-only (get-user-deposit (user principal))
  (default-to u0 (map-get? user-deposits user))
)

;; Get user's accumulated rewards
(define-read-only (get-user-rewards (user principal))
  (default-to u0 (map-get? user-rewards user))
)

;; Get user's total claimed rewards
(define-read-only (get-user-total-claimed (user principal))
  (default-to u0 (map-get? user-total-claimed user))
)

;; Get current yield rate in basis points
(define-read-only (get-yield-rate)
  (var-get yield-rate)
)

;; Get vault's sBTC balance
(define-read-only (get-vault-balance)
  (contract-call? 'ST1F7QA2MDF17S807EPA36TSS8AMEFY4KA9TVGWXT.sbtc-token
    get-balance (as-contract tx-sender)
  )
)

;; Get protocol configuration
(define-read-only (get-protocol-info)
  {
    yield-rate: (var-get yield-rate),
    max-deposit-limit: (var-get max-deposit-limit),
    emergency-mode: (var-get emergency-mode),
    protocol-paused: (var-get protocol-paused),
    admin: (var-get vault-admin),
    timelock-period: (var-get admin-actions-timelock)
  }
)

;; Calculate pending rewards for a user with enhanced precision
(define-read-only (calculate-pending-rewards (user principal))
  (let (
      (user-deposit (get-user-deposit user))
      (last-deposit (default-to u0 (map-get? last-deposit-block user)))
      (current-block stacks-block-height)
      (blocks-elapsed (if (> current-block last-deposit)
        (- current-block last-deposit)
        u0
      ))
    )
    (if (or (is-eq user-deposit u0) (is-eq blocks-elapsed u0))
      u0
      ;; Enhanced calculation with overflow protection
      (let (
          (yield-period-value (if (is-eq (var-get yield-period) u0)
            u1
            (var-get yield-period)
          ))
          ;; Cap elapsed blocks to prevent overflow (max ~69 days)
          (blocks-elapsed-capped (if (> blocks-elapsed u10000)
            u10000
            blocks-elapsed
          ))
          ;; Calculate with enhanced precision
          (rate-factor (/ (* (var-get yield-rate) PRECISION_FACTOR) 
   (* u100 yield-period-value)))
          (rewards-raw (/ (* user-deposit rate-factor blocks-elapsed-capped) 
   PRECISION_FACTOR))
        )
        ;; Ensure rewards don't exceed reasonable bounds
        (if (> rewards-raw (/ user-deposit u10))
          (/ user-deposit u10) ;; Cap at 10% of deposit
          rewards-raw
        )
      )
    )
  )
)

;; Get user's complete position info
(define-read-only (get-user-position (user principal))
  (let (
      (deposit (get-user-deposit user))
      (rewards (get-user-rewards user))
      (pending (calculate-pending-rewards user))
      (total-claimed (get-user-total-claimed user))
    )
    {
      deposit: deposit,
      accumulated-rewards: rewards,
      pending-rewards: pending,
      total-rewards: (+ rewards pending),
      total-claimed: total-claimed,
      last-deposit-block: (default-to u0 (map-get? last-deposit-block user))
    }
  )
)

;; PUBLIC FUNCTIONS

;; Deposit sBTC into the yield vault
(define-public (deposit-sbtc (amount uint))
  (let (
      (current-deposit (get-user-deposit tx-sender))
      (new-total (+ current-deposit amount))
    )
    ;; Pre-flight checks
    (asserts! (not (var-get protocol-paused)) (err ERR_UNAUTHORIZED))
    (asserts! (not (var-get emergency-mode)) (err ERR_EMERGENCY_MODE_ACTIVE))
    (asserts! (> amount u0) (err ERR_INSUFFICIENT_BALANCE))
    (asserts! (<= new-total (var-get max-deposit-limit)) (err ERR_DEPOSIT_LIMIT_REACHED))
    
    ;; Calculate and update pending rewards before deposit
    (let ((pending-rewards (calculate-pending-rewards tx-sender)))
      ;; Transfer sBTC to vault
      (match (contract-call? 'ST1F7QA2MDF17S807EPA36TSS8AMEFY4KA9TVGWXT.sbtc-token
        transfer amount tx-sender (as-contract tx-sender) none
      )
        success (begin
          ;; Update user state
          (map-set user-rewards tx-sender
            (+ (get-user-rewards tx-sender) pending-rewards)
          )
          (map-set user-deposits tx-sender new-total)
          (map-set last-deposit-block tx-sender stacks-block-height)
          
          ;; Log deposit event (using unwrap! since we know it succeeds)
          (unwrap! (log-deposit tx-sender amount) (err ERR_DEPOSIT_FAILED))
          
          ;; Update protocol stats
          (unwrap! (update-daily-stats amount u0) (err ERR_DEPOSIT_FAILED))
          
          (ok amount)
        )
        error (err ERR_DEPOSIT_FAILED)
      )
    )
  )
)

;; Withdraw sBTC from the vault
(define-public (withdraw-sbtc (amount uint))
  (let (
      (current-deposit (get-user-deposit tx-sender))
      (pending-rewards (calculate-pending-rewards tx-sender))
    )
    ;; Validation checks
    (asserts! (> amount u0) (err ERR_INSUFFICIENT_BALANCE))
    (asserts! (<= amount current-deposit) (err ERR_INSUFFICIENT_BALANCE))
    
    ;; Update state first (CEI pattern)
    (map-set user-deposits tx-sender (- current-deposit amount))
    (map-set user-rewards tx-sender
      (+ (get-user-rewards tx-sender) pending-rewards)
    )
    (map-set last-deposit-block tx-sender stacks-block-height)
    
    ;; Execute transfer
    (match (as-contract (contract-call? 'ST1F7QA2MDF17S807EPA36TSS8AMEFY4KA9TVGWXT.sbtc-token
      transfer amount tx-sender tx-sender none
    ))
      success (begin
        ;; Log withdrawal event
        (unwrap! (log-withdrawal tx-sender amount) (err ERR_WITHDRAW_FAILED))
        (ok amount)
      )
      error (begin
        ;; Revert state on failure
        (map-set user-deposits tx-sender current-deposit)
        (map-set user-rewards tx-sender
          (- (get-user-rewards tx-sender) pending-rewards)
        )
        (err ERR_WITHDRAW_FAILED)
      )
    )
  )
)

;; Claim accumulated rewards
(define-public (claim-rewards)
  (let (
      (pending-rewards (calculate-pending-rewards tx-sender))
      (accumulated-rewards (get-user-rewards tx-sender))
      (total-rewards (+ accumulated-rewards pending-rewards))
    )
    ;; Validation
    (asserts! (> total-rewards u0) (err ERR_INSUFFICIENT_BALANCE))
    (asserts! (<= total-rewards 
      (unwrap! (get-vault-balance) (err ERR_INSUFFICIENT_VAULT_FUNDS))
    ) (err ERR_INSUFFICIENT_VAULT_FUNDS))
    
    ;; Update state
    (map-set user-rewards tx-sender u0)
    (map-set last-deposit-block tx-sender stacks-block-height)
    (map-set user-total-claimed tx-sender
      (+ (get-user-total-claimed tx-sender) total-rewards)
    )
    
    ;; Transfer rewards
    (match (as-contract (contract-call? 'ST1F7QA2MDF17S807EPA36TSS8AMEFY4KA9TVGWXT.sbtc-token
      transfer total-rewards tx-sender tx-sender none
    ))
      success (begin
        ;; Log reward claim
        (unwrap! (log-reward-claim tx-sender total-rewards) (err ERR_WITHDRAW_FAILED))
        (ok total-rewards)
      )
      error (begin
        ;; Revert state on failure
        (map-set user-rewards tx-sender accumulated-rewards)
        (map-set user-total-claimed tx-sender
          (- (get-user-total-claimed tx-sender) total-rewards)
        )
        (err ERR_WITHDRAW_FAILED)
      )
    )
  )
)

;; Emergency withdrawal (only during emergency mode)
(define-public (emergency-withdraw)
  (begin
    (asserts! (var-get emergency-mode) (err ERR_UNAUTHORIZED))
    (let (
        (user-deposit (get-user-deposit tx-sender))
      )
      (asserts! (> user-deposit u0) (err ERR_INSUFFICIENT_BALANCE))
      
      ;; Clear user's deposit first
      (map-set user-deposits tx-sender u0)
      (map-set user-rewards tx-sender u0) ;; Clear rewards in emergency
      
      ;; Transfer tokens
      (match (as-contract (contract-call? 'ST1F7QA2MDF17S807EPA36TSS8AMEFY4KA9TVGWXT.sbtc-token
        transfer user-deposit tx-sender tx-sender none
      ))
        success (begin
          (unwrap! (log-emergency-withdrawal tx-sender user-deposit) (err ERR_WITHDRAW_FAILED))
          (ok user-deposit)
        )
        error (begin
          ;; Restore state on failure
          (map-set user-deposits tx-sender user-deposit)
          (err ERR_WITHDRAW_FAILED)
        )
      )
    )
  )
)

;; ADMINISTRATIVE FUNCTIONS

;; Enable emergency mode (immediate effect)
(define-public (enable-emergency-mode)
  (begin
    (asserts! (is-eq tx-sender (var-get vault-admin)) (err ERR_UNAUTHORIZED))
    (var-set emergency-mode true)
    (var-set protocol-paused true) ;; Also pause protocol
    (print { event: "emergency-mode-enabled", admin: tx-sender, block: stacks-block-height })
    (ok true)
  )
)

;; Disable emergency mode (admin only)
(define-public (disable-emergency-mode)
  (begin
    (asserts! (is-eq tx-sender (var-get vault-admin)) (err ERR_UNAUTHORIZED))
    (var-set emergency-mode false)
    (print { event: "emergency-mode-disabled", admin: tx-sender, block: stacks-block-height })
    (ok true)
  )
)

;; Pause/unpause protocol
(define-public (set-protocol-pause (paused bool))
  (begin
    (asserts! (is-eq tx-sender (var-get vault-admin)) (err ERR_UNAUTHORIZED))
    (var-set protocol-paused paused)
    (print { event: "protocol-pause-changed", paused: paused, admin: tx-sender })
    (ok true)
  )
)

;; Schedule yield rate change (with timelock)
(define-public (schedule-yield-rate-change (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender (var-get vault-admin)) (err ERR_UNAUTHORIZED))
    (asserts! (and (>= new-rate u0) (<= new-rate MAX_YIELD_RATE))
      (err ERR_INVALID_YIELD_RATE)
    )
    
    (map-set pending-admin-actions {
      action: "set-yield-rate",
      param: new-rate,
    } { 
      scheduled-at: stacks-block-height,
      executed: false
    })
    
    (print { 
      event: "yield-rate-scheduled", 
      new-rate: new-rate, 
      execution-block: (+ stacks-block-height (var-get admin-actions-timelock))
    })
    (ok true)
  )
)

;; Execute scheduled yield rate change
(define-public (execute-yield-rate-change (new-rate uint))
  (let (
      (scheduled-action (unwrap! 
        (map-get? pending-admin-actions {
          action: "set-yield-rate",
          param: new-rate,
        })
        (err ERR_UNAUTHORIZED)
      ))
    )
    (asserts! (is-eq tx-sender (var-get vault-admin)) (err ERR_UNAUTHORIZED))
    (asserts! (not (get executed scheduled-action)) (err ERR_UNAUTHORIZED))
    (asserts! (and (>= new-rate u0) (<= new-rate MAX_YIELD_RATE))
      (err ERR_INVALID_YIELD_RATE)
    )
    (asserts!
      (>= stacks-block-height
        (+ (get scheduled-at scheduled-action) (var-get admin-actions-timelock))
      )
      (err ERR_TIMELOCK_NOT_EXPIRED)
    )
    
    ;; Execute change
    (var-set yield-rate new-rate)
    
    ;; Mark as executed
    (map-set pending-admin-actions {
      action: "set-yield-rate",
      param: new-rate,
    } { 
      scheduled-at: (get scheduled-at scheduled-action),
      executed: true
    })
    
    (print { event: "yield-rate-updated", new-rate: new-rate })
    (ok true)
  )
)

;; Update maximum deposit limit
(define-public (set-max-deposit-limit (new-limit uint))
  (begin
    (asserts! (is-eq tx-sender (var-get vault-admin)) (err ERR_UNAUTHORIZED))
    (asserts!
      (and (>= new-limit MIN_DEPOSIT_LIMIT) (<= new-limit MAX_DEPOSIT_LIMIT))
      (err ERR_INVALID_DEPOSIT_LIMIT)
    )
    (var-set max-deposit-limit new-limit)
    (print { event: "deposit-limit-updated", new-limit: new-limit })
    (ok true)
  )
)

;; Transfer admin rights
(define-public (set-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get vault-admin)) (err ERR_UNAUTHORIZED))
    (asserts! (is-standard new-admin) (err ERR_UNAUTHORIZED))
    (var-set vault-admin new-admin)
    (print { event: "admin-transferred", old-admin: tx-sender, new-admin: new-admin })
    (ok true)
  )
)

;; Fund vault with sBTC for reward distribution
(define-public (fund-vault (amount uint))
  (begin
    (asserts! (> amount u0) (err ERR_INSUFFICIENT_BALANCE))
    (match (contract-call? 'ST1F7QA2MDF17S807EPA36TSS8AMEFY4KA9TVGWXT.sbtc-token 
      transfer amount tx-sender (as-contract tx-sender) none
    )
      success (begin
        (print { event: "vault-funded", amount: amount, funder: tx-sender })
        (ok amount)
      )
      error (err ERR_DEPOSIT_FAILED)
    )
  )
)

;; UTILITY FUNCTIONS

;; Update global accumulator for yield tracking
(define-public (update-global-accumulator)
  (let (
      (blocks-since-last (- stacks-block-height (var-get last-yield-distribution)))
      (rate-contribution (* blocks-since-last (var-get yield-rate)))
    )
    (var-set global-accumulator
      (+ (var-get global-accumulator) rate-contribution)
    )
    (var-set last-yield-distribution stacks-block-height)
    (ok true)
  )
)

;; Update daily statistics
(define-private (update-daily-stats (deposit-amount uint) (reward-amount uint))
  (let (
      (current-day (/ stacks-block-height BLOCKS_PER_DAY))
      (current-stats (default-to 
        { total-deposits: u0, total-rewards: u0, active-users: u0 }
        (map-get? daily-stats current-day)
      ))
    )
    (map-set daily-stats current-day {
      total-deposits: (+ (get total-deposits current-stats) deposit-amount),
      total-rewards: (+ (get total-rewards current-stats) reward-amount),
      active-users: (+ (get active-users current-stats) u1)
    })
    (ok (var-get next-event-id))
  )
)

;; EVENT LOGGING

;; Log deposit event
(define-private (log-deposit (user principal) (amount uint))
  (let ((event-id (var-get next-event-id)))
    (print {
      event: "deposit",
      user: user,
      amount: amount,
      id: event-id,
      block: stacks-block-height
    })
    (var-set next-event-id (+ event-id u1))
    (ok event-id)
  )
)

;; Log withdrawal event
(define-private (log-withdrawal (user principal) (amount uint))
  (let ((event-id (var-get next-event-id)))
    (print {
      event: "withdrawal",
      user: user,
      amount: amount,
      id: event-id,
      block: stacks-block-height
    })
    (var-set next-event-id (+ event-id u1))
    (ok event-id)
  )
)

;; Log reward claim event
(define-private (log-reward-claim (user principal) (amount uint))
  (let ((event-id (var-get next-event-id)))
    (print {
      event: "reward-claim",
      user: user,
      amount: amount,
      id: event-id,
      block: stacks-block-height
    })
    (var-set next-event-id (+ event-id u1))
    (ok event-id)
  )
)

;; Log emergency withdrawal event
(define-private (log-emergency-withdrawal (user principal) (amount uint))
  (let ((event-id (var-get next-event-id)))
    (print {
      event: "emergency-withdrawal",
      user: user,
      amount: amount,
      id: event-id,
      block: stacks-block-height
    })
    (var-set next-event-id (+ event-id u1))
    (ok event-id)
  )
)

;; LEGACY COMPATIBILITY

;; Legacy function for backwards compatibility
(define-public (set-yield-rate (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender (var-get vault-admin)) (err ERR_UNAUTHORIZED))
    (asserts! (and (>= new-rate u0) (<= new-rate MAX_YIELD_RATE)) 
      (err ERR_INVALID_YIELD_RATE)
    )
    (var-set yield-rate new-rate)
    (print { event: "yield-rate-set-immediate", new-rate: new-rate })
    (ok true)
  )
)

;; Legacy token contract update
(define-public (update-token-contract (new-address principal))
  (begin
    (asserts! (is-eq tx-sender (var-get vault-admin)) (err ERR_UNAUTHORIZED))
    (asserts! (is-standard new-address) (err ERR_INVALID_TOKEN_CONTRACT))
    (var-set token-contract-address new-address)
    (print { event: "token-contract-updated", new-address: new-address })
    (ok true)
  )
)