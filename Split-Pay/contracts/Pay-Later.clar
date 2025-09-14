;; PayBits - Buy Now, Pay Later Smart Contract
;; A comprehensive BNPL system allowing users to split payments into installments

;; ===============================================
;; CONSTANTS AND ERROR CODES
;; ===============================================

(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-INVALID-AMOUNT (err u101))
(define-constant ERR-INVALID-INSTALLMENTS (err u102))
(define-constant ERR-LOAN-NOT-FOUND (err u103))
(define-constant ERR-PAYMENT-ALREADY-MADE (err u104))
(define-constant ERR-INSUFFICIENT-BALANCE (err u105))
(define-constant ERR-LOAN-ALREADY-COMPLETED (err u106))
(define-constant ERR-INVALID-MERCHANT (err u107))
(define-constant ERR-LOAN-OVERDUE (err u108))
(define-constant ERR-INVALID-PARAMETERS (err u109))
(define-constant ERR-CREDIT-LIMIT-EXCEEDED (err u110))
(define-constant ERR-INVALID-PRINCIPAL (err u111))
(define-constant ERR-INVALID-LOAN-ID (err u112))

;; Contract configuration constants
(define-constant MAX-INSTALLMENTS u12)
(define-constant MIN-INSTALLMENTS u2)
(define-constant DEFAULT-INTEREST-RATE u500) ;; 5% (in basis points)
(define-constant LATE-FEE-RATE u200) ;; 2% (in basis points)
(define-constant MAX-CREDIT-LIMIT u1000000000) ;; 10,000 STX in microSTX
(define-constant BASIS-POINTS u10000)
(define-constant MIN-AMOUNT u1000000) ;; 1 STX minimum loan amount
(define-constant MAX-AMOUNT u10000000000) ;; 100,000 STX maximum loan amount
(define-constant MIN-WITHDRAWAL u1000000) ;; 1 STX minimum withdrawal

;; ===============================================
;; DATA VARIABLES
;; ===============================================

(define-data-var next-loan-id uint u1)
(define-data-var contract-paused bool false)
(define-data-var default-interest-rate uint DEFAULT-INTEREST-RATE)
(define-data-var platform-fee-rate uint u100) ;; 1% platform fee

;; ===============================================
;; DATA MAPS
;; ===============================================

;; Loan structure
(define-map loans
    { loan-id: uint }
    {
        borrower: principal,
        merchant: principal,
        total-amount: uint,
        installment-amount: uint,
        installments-total: uint,
        installments-paid: uint,
        interest-rate: uint,
        created-at: uint,
        due-date: uint,
        status: (string-ascii 20), ;; "active", "completed", "defaulted"
        late-fees: uint
    }
)

;; Payment history for each loan
(define-map payments
    { loan-id: uint, payment-number: uint }
    {
        amount: uint,
        paid-at: uint,
        late-fee: uint,
        status: (string-ascii 10) ;; "paid", "pending", "overdue"
    }
)

;; User credit profiles
(define-map user-profiles
    { user: principal }
    {
        credit-limit: uint,
        total-borrowed: uint,
        successful-loans: uint,
        defaulted-loans: uint,
        credit-score: uint
    }
)

;; Registered merchants
(define-map merchants
    { merchant: principal }
    {
        name: (string-ascii 50),
        fee-rate: uint,
        total-sales: uint,
        active: bool
    }
)

;; User's active loans (for quick lookup)
(define-map user-loans
    { user: principal, loan-index: uint }
    { loan-id: uint }
)

(define-map user-loan-count
    { user: principal }
    { count: uint }
)

;; ===============================================
;; VALIDATION FUNCTIONS
;; ===============================================

(define-private (validate-principal (user principal))
    (and 
        (not (is-eq user CONTRACT-OWNER))
        (not (is-eq user (as-contract tx-sender)))
    )
)

(define-private (validate-amount (amount uint))
    (and 
        (>= amount MIN-AMOUNT)
        (<= amount MAX-AMOUNT)
    )
)

(define-private (validate-installments (installments uint))
    (and 
        (>= installments MIN-INSTALLMENTS)
        (<= installments MAX-INSTALLMENTS)
    )
)

(define-private (validate-loan-id (loan-id uint))
    (and 
        (> loan-id u0)
        (< loan-id (var-get next-loan-id))
    )
)

(define-private (validate-merchant-name (name (string-ascii 50)))
    (> (len name) u0)
)

(define-private (validate-fee-rate (fee-rate uint))
    (<= fee-rate u1000) ;; Max 10%
)

(define-private (validate-withdrawal-amount (amount uint))
    (and 
        (>= amount MIN-WITHDRAWAL)
        (<= amount (stx-get-balance (as-contract tx-sender)))
    )
)

;; ===============================================
;; PRIVATE FUNCTIONS
;; ===============================================

(define-private (calculate-interest (principal-amount uint) (rate uint) (periods uint))
    (/ (* (* principal-amount rate) periods) (* BASIS-POINTS u12))
)

(define-private (calculate-installment-amount (total-amount uint) (installments uint) (interest-rate uint))
    (let ((interest (calculate-interest total-amount interest-rate installments)))
        (/ (+ total-amount interest) installments)
    )
)

(define-private (is-payment-overdue (due-date uint))
    (> burn-block-height due-date)
)

(define-private (calculate-late-fee (amount uint))
    (/ (* amount LATE-FEE-RATE) BASIS-POINTS)
)

(define-private (update-credit-score (user principal) (payment-success bool))
    (let ((profile (default-to 
                    { credit-limit: u100000000, total-borrowed: u0, successful-loans: u0, 
                      defaulted-loans: u0, credit-score: u650 }
                    (map-get? user-profiles { user: user }))))
        (if payment-success
            (let ((new-score (+ (get credit-score profile) u5)))
                (map-set user-profiles { user: user }
                    (merge profile { 
                        credit-score: (if (> new-score u850) u850 new-score)
                    }))
            )
            (let ((current-score (get credit-score profile))
                  (penalty u20))
                (map-set user-profiles { user: user }
                    (merge profile { 
                        credit-score: (if (< current-score penalty) u300 (- current-score penalty))
                    }))
            )
        )
    )
)

(define-private (add-user-loan (user principal) (loan-id uint))
    (let ((current-count (default-to u0 (get count (map-get? user-loan-count { user: user })))))
        (map-set user-loans { user: user, loan-index: current-count } { loan-id: loan-id })
        (map-set user-loan-count { user: user } { count: (+ current-count u1) })
    )
)

;; ===============================================
;; PUBLIC FUNCTIONS - ADMIN
;; ===============================================

(define-public (set-contract-paused (paused bool))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        (var-set contract-paused paused)
        (ok true)
    )
)

(define-public (set-interest-rate (new-rate uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        (asserts! (<= new-rate u2000) ERR-INVALID-PARAMETERS) ;; Max 20%
        (var-set default-interest-rate new-rate)
        (ok true)
    )
)

(define-public (register-merchant (merchant principal) (name (string-ascii 50)) (fee-rate uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        (asserts! (validate-principal merchant) ERR-INVALID-PRINCIPAL)
        (asserts! (validate-merchant-name name) ERR-INVALID-PARAMETERS)
        (asserts! (validate-fee-rate fee-rate) ERR-INVALID-PARAMETERS)
        
        (map-set merchants { merchant: merchant }
            {
                name: name,
                fee-rate: fee-rate,
                total-sales: u0,
                active: true
            }
        )
        (ok true)
    )
)

;; ===============================================
;; PUBLIC FUNCTIONS - MERCHANT
;; ===============================================

(define-public (create-loan (borrower principal) (amount uint) (installments uint))
    (let (
        (loan-id (var-get next-loan-id))
        (merchant-data (map-get? merchants { merchant: tx-sender }))
        (user-profile (default-to 
                      { credit-limit: u100000000, total-borrowed: u0, successful-loans: u0, 
                        defaulted-loans: u0, credit-score: u650 }
                      (map-get? user-profiles { user: borrower })))
        (interest-rate (var-get default-interest-rate))
        (installment-amount (calculate-installment-amount amount installments interest-rate))
        (due-date (+ burn-block-height u144)) ;; ~24 hours in blocks
    )
        ;; Input validations
        (asserts! (not (var-get contract-paused)) ERR-UNAUTHORIZED)
        (asserts! (validate-principal borrower) ERR-INVALID-PRINCIPAL)
        (asserts! (validate-amount amount) ERR-INVALID-AMOUNT)
        (asserts! (validate-installments installments) ERR-INVALID-INSTALLMENTS)
        
        ;; Business logic validations
        (asserts! (is-some merchant-data) ERR-INVALID-MERCHANT)
        (asserts! (get active (unwrap-panic merchant-data)) ERR-INVALID-MERCHANT)
        (asserts! (<= (+ (get total-borrowed user-profile) amount) (get credit-limit user-profile)) ERR-CREDIT-LIMIT-EXCEEDED)
        
        ;; Transfer funds to merchant
        (try! (stx-transfer? amount (as-contract tx-sender) tx-sender))
        
        ;; Create loan record
        (map-set loans { loan-id: loan-id }
            {
                borrower: borrower,
                merchant: tx-sender,
                total-amount: amount,
                installment-amount: installment-amount,
                installments-total: installments,
                installments-paid: u0,
                interest-rate: interest-rate,
                created-at: burn-block-height,
                due-date: due-date,
                status: "active",
                late-fees: u0
            }
        )
        
        ;; Initialize first payment as pending
        (map-set payments { loan-id: loan-id, payment-number: u1 }
            {
                amount: installment-amount,
                paid-at: u0,
                late-fee: u0,
                status: "pending"
            }
        )
        
        ;; Update user profile
        (map-set user-profiles { user: borrower }
            (merge user-profile { total-borrowed: (+ (get total-borrowed user-profile) amount) })
        )
        
        ;; Update merchant stats
        (map-set merchants { merchant: tx-sender }
            (merge (unwrap-panic merchant-data) 
                   { total-sales: (+ (get total-sales (unwrap-panic merchant-data)) amount) })
        )
        
        ;; Add to user's loan list
        (add-user-loan borrower loan-id)
        
        ;; Increment loan counter
        (var-set next-loan-id (+ loan-id u1))
        
        (ok loan-id)
    )
)

;; ===============================================
;; PUBLIC FUNCTIONS - USER
;; ===============================================

(define-public (make-payment (loan-id uint))
    (let (
        (loan-data (unwrap! (map-get? loans { loan-id: loan-id }) ERR-LOAN-NOT-FOUND))
        (next-payment-num (+ (get installments-paid loan-data) u1))
        (payment-data (unwrap! (map-get? payments { loan-id: loan-id, payment-number: next-payment-num }) ERR-PAYMENT-ALREADY-MADE))
        (is-overdue (is-payment-overdue (get due-date loan-data)))
        (late-fee (if is-overdue (calculate-late-fee (get amount payment-data)) u0))
        (total-payment (+ (get amount payment-data) late-fee))
    )
        ;; Input validations
        (asserts! (validate-loan-id loan-id) ERR-INVALID-LOAN-ID)
        
        ;; Business logic validations
        (asserts! (is-eq tx-sender (get borrower loan-data)) ERR-UNAUTHORIZED)
        (asserts! (is-eq (get status loan-data) "active") ERR-LOAN-ALREADY-COMPLETED)
        (asserts! (is-eq (get status payment-data) "pending") ERR-PAYMENT-ALREADY-MADE)
        
        ;; Transfer payment
        (try! (stx-transfer? total-payment tx-sender (as-contract tx-sender)))
        
        ;; Update payment record
        (map-set payments { loan-id: loan-id, payment-number: next-payment-num }
            (merge payment-data {
                paid-at: burn-block-height,
                late-fee: late-fee,
                status: "paid"
            })
        )
        
        ;; Update loan record
        (let ((new-installments-paid (+ (get installments-paid loan-data) u1))
              (new-late-fees (+ (get late-fees loan-data) late-fee))
              (loan-completed (is-eq new-installments-paid (get installments-total loan-data))))
            
            (map-set loans { loan-id: loan-id }
                (merge loan-data {
                    installments-paid: new-installments-paid,
                    late-fees: new-late-fees,
                    status: (if loan-completed "completed" "active"),
                    due-date: (if loan-completed u0 (+ burn-block-height u144)) ;; Next payment due in ~24 hours
                })
            )
            
            ;; If not completed, set up next payment
            (if (not loan-completed)
                (map-set payments { loan-id: loan-id, payment-number: (+ next-payment-num u1) }
                    {
                        amount: (get installment-amount loan-data),
                        paid-at: u0,
                        late-fee: u0,
                        status: "pending"
                    }
                )
                ;; Loan completed - update user profile
                (let ((user-profile (unwrap-panic (map-get? user-profiles { user: tx-sender }))))
                    (map-set user-profiles { user: tx-sender }
                        (merge user-profile {
                            total-borrowed: (- (get total-borrowed user-profile) (get total-amount loan-data)),
                            successful-loans: (+ (get successful-loans user-profile) u1)
                        })
                    )
                )
            )
        )
        
        ;; Update credit score
        (update-credit-score tx-sender (not is-overdue))
        
        (ok true)
    )
)

(define-public (get-user-credit-limit (user principal))
    (begin
        (asserts! (validate-principal user) ERR-INVALID-PRINCIPAL)
        (ok (get credit-limit (default-to 
                              { credit-limit: u100000000, total-borrowed: u0, successful-loans: u0, 
                                defaulted-loans: u0, credit-score: u650 }
                              (map-get? user-profiles { user: user }))))
    )
)

;; ===============================================
;; READ-ONLY FUNCTIONS
;; ===============================================

(define-read-only (get-loan (loan-id uint))
    (if (validate-loan-id loan-id)
        (map-get? loans { loan-id: loan-id })
        none
    )
)

(define-read-only (get-payment (loan-id uint) (payment-number uint))
    (if (and (validate-loan-id loan-id) (> payment-number u0))
        (map-get? payments { loan-id: loan-id, payment-number: payment-number })
        none
    )
)

(define-read-only (get-user-profile (user principal))
    (if (validate-principal user)
        (map-get? user-profiles { user: user })
        none
    )
)

(define-read-only (get-merchant (merchant principal))
    (if (validate-principal merchant)
        (map-get? merchants { merchant: merchant })
        none
    )
)

(define-read-only (get-user-loans (user principal))
    (if (validate-principal user)
        (let ((loan-count (default-to u0 (get count (map-get? user-loan-count { user: user })))))
            (list 
                (if (> loan-count u0) (map-get? user-loans { user: user, loan-index: u0 }) none)
                (if (> loan-count u1) (map-get? user-loans { user: user, loan-index: u1 }) none)
                (if (> loan-count u2) (map-get? user-loans { user: user, loan-index: u2 }) none)
                (if (> loan-count u3) (map-get? user-loans { user: user, loan-index: u3 }) none)
                (if (> loan-count u4) (map-get? user-loans { user: user, loan-index: u4 }) none)
                (if (> loan-count u5) (map-get? user-loans { user: user, loan-index: u5 }) none)
                (if (> loan-count u6) (map-get? user-loans { user: user, loan-index: u6 }) none)
                (if (> loan-count u7) (map-get? user-loans { user: user, loan-index: u7 }) none)
                (if (> loan-count u8) (map-get? user-loans { user: user, loan-index: u8 }) none)
                (if (> loan-count u9) (map-get? user-loans { user: user, loan-index: u9 }) none)
            )
        )
        (list none none none none none none none none none none)
    )
)

(define-read-only (calculate-next-payment (loan-id uint))
    (if (validate-loan-id loan-id)
        (let (
            (loan-data (unwrap! (map-get? loans { loan-id: loan-id }) ERR-LOAN-NOT-FOUND))
            (next-payment-num (+ (get installments-paid loan-data) u1))
        )
            (if (<= next-payment-num (get installments-total loan-data))
                (ok {
                    payment-number: next-payment-num,
                    amount: (get installment-amount loan-data),
                    due-date: (get due-date loan-data),
                    is-overdue: (is-payment-overdue (get due-date loan-data))
                })
                ERR-LOAN-ALREADY-COMPLETED
            )
        )
        ERR-INVALID-LOAN-ID
    )
)

(define-read-only (get-contract-stats)
    {
        total-loans: (- (var-get next-loan-id) u1),
        contract-paused: (var-get contract-paused),
        default-interest-rate: (var-get default-interest-rate),
        platform-fee-rate: (var-get platform-fee-rate)
    }
)

;; ===============================================
;; EMERGENCY FUNCTIONS
;; ===============================================

(define-public (emergency-withdraw (amount uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        (asserts! (var-get contract-paused) ERR-UNAUTHORIZED)
        (asserts! (validate-withdrawal-amount amount) ERR-INVALID-AMOUNT)
        (try! (as-contract (stx-transfer? amount tx-sender CONTRACT-OWNER)))
        (ok true)
    )
)

(define-public (mark-loan-default (loan-id uint))
    (let ((loan-data (unwrap! (map-get? loans { loan-id: loan-id }) ERR-LOAN-NOT-FOUND)))
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        (asserts! (validate-loan-id loan-id) ERR-INVALID-LOAN-ID)
        (asserts! (is-eq (get status loan-data) "active") ERR-LOAN-ALREADY-COMPLETED)
        
        ;; Mark loan as defaulted
        (map-set loans { loan-id: loan-id }
            (merge loan-data { status: "defaulted" })
        )
        
        ;; Update user profile
        (let ((user-profile (unwrap-panic (map-get? user-profiles { user: (get borrower loan-data) }))))
            (map-set user-profiles { user: (get borrower loan-data) }
                (merge user-profile {
                    defaulted-loans: (+ (get defaulted-loans user-profile) u1)
                })
            )
        )
        
        ;; Update credit score negatively
        (update-credit-score (get borrower loan-data) false)
        
        (ok true)
    )
)