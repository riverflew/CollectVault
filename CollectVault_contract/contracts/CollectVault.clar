;; title: CollectVault
;; version: 1.0.0
;; summary: Escrow contract for high-value collectibles
;; description: A secure escrow system for tokenized payments, holding funds until
;;              off-chain physical verification of collectibles is completed.

;; traits
;;

;; token definitions
;;

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-ESCROW-NOT-FOUND (err u101))
(define-constant ERR-ESCROW-ALREADY-EXISTS (err u102))
(define-constant ERR-INVALID-AMOUNT (err u103))
(define-constant ERR-INVALID-STATE (err u104))
(define-constant ERR-TRANSFER-FAILED (err u105))
(define-constant ERR-NOT-BUYER (err u106))
(define-constant ERR-NOT-SELLER (err u107))
(define-constant ERR-NOT-VERIFIER (err u108))
(define-constant ERR-ESCROW-EXPIRED (err u109))
(define-constant ERR-ESCROW-NOT-EXPIRED (err u110))

;; Escrow states
(define-constant STATE-CREATED u0)
(define-constant STATE-FUNDED u1)
(define-constant STATE-VERIFIED u2)
(define-constant STATE-COMPLETED u3)
(define-constant STATE-DISPUTED u4)
(define-constant STATE-REFUNDED u5)
(define-constant STATE-CANCELLED u6)

;; data vars
(define-data-var escrow-nonce uint u0)
(define-data-var default-expiry-blocks uint u4320) ;; ~30 days at 10 min blocks

;; data maps
(define-map escrows
    uint
    {
        buyer: principal,
        seller: principal,
        verifier: principal,
        amount: uint,
        collectible-id: (string-ascii 64),
        description: (string-ascii 256),
        state: uint,
        created-at: uint,
        expires-at: uint,
        verification-notes: (string-ascii 256)
    }
)

(define-map user-escrows
    principal
    (list 50 uint)
)

;; public functions

;; Create a new escrow for a collectible purchase
(define-public (create-escrow
    (seller principal)
    (verifier principal)
    (amount uint)
    (collectible-id (string-ascii 64))
    (description (string-ascii 256))
    (expiry-blocks uint))
    (let
        (
            (escrow-id (var-get escrow-nonce))
            (buyer tx-sender)
            (expires-at (+ stacks-block-height (if (> expiry-blocks u0) expiry-blocks (var-get default-expiry-blocks))))
        )
        ;; Validate inputs
        (asserts! (> amount u0) ERR-INVALID-AMOUNT)
        (asserts! (not (is-eq buyer seller)) ERR-NOT-AUTHORIZED)

        ;; Create escrow entry
        (map-set escrows escrow-id {
            buyer: buyer,
            seller: seller,
            verifier: verifier,
            amount: amount,
            collectible-id: collectible-id,
            description: description,
            state: STATE-CREATED,
            created-at: stacks-block-height,
            expires-at: expires-at,
            verification-notes: ""
        })

        ;; Update user escrow lists
        (update-user-escrows buyer escrow-id)
        (update-user-escrows seller escrow-id)

        ;; Increment nonce
        (var-set escrow-nonce (+ escrow-id u1))

        (ok escrow-id)
    )
)

;; Fund an escrow (buyer deposits STX)
(define-public (fund-escrow (escrow-id uint))
    (let
        (
            (escrow (unwrap! (map-get? escrows escrow-id) ERR-ESCROW-NOT-FOUND))
            (buyer (get buyer escrow))
            (amount (get amount escrow))
        )
        ;; Validate caller and state
        (asserts! (is-eq tx-sender buyer) ERR-NOT-BUYER)
        (asserts! (is-eq (get state escrow) STATE-CREATED) ERR-INVALID-STATE)
        (asserts! (<= stacks-block-height (get expires-at escrow)) ERR-ESCROW-EXPIRED)

        ;; Transfer STX to contract
        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))

        ;; Update escrow state
        (map-set escrows escrow-id (merge escrow { state: STATE-FUNDED }))

        (ok true)
    )
)

;; Verifier confirms physical verification is complete
(define-public (verify-collectible (escrow-id uint) (notes (string-ascii 256)))
    (let
        (
            (escrow (unwrap! (map-get? escrows escrow-id) ERR-ESCROW-NOT-FOUND))
        )
        ;; Validate caller and state
        (asserts! (is-eq tx-sender (get verifier escrow)) ERR-NOT-VERIFIER)
        (asserts! (is-eq (get state escrow) STATE-FUNDED) ERR-INVALID-STATE)
        (asserts! (<= stacks-block-height (get expires-at escrow)) ERR-ESCROW-EXPIRED)

        ;; Update escrow state and notes
        (map-set escrows escrow-id (merge escrow {
            state: STATE-VERIFIED,
            verification-notes: notes
        }))

        (ok true)
    )
)

;; Release funds to seller after verification
(define-public (release-funds (escrow-id uint))
    (let
        (
            (escrow (unwrap! (map-get? escrows escrow-id) ERR-ESCROW-NOT-FOUND))
            (seller (get seller escrow))
            (amount (get amount escrow))
        )
        ;; Either buyer releases after verification, or verifier can release
        (asserts! (or
            (is-eq tx-sender (get buyer escrow))
            (is-eq tx-sender (get verifier escrow)))
            ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get state escrow) STATE-VERIFIED) ERR-INVALID-STATE)

        ;; Transfer STX to seller
        (try! (as-contract (stx-transfer? amount tx-sender seller)))

        ;; Update escrow state
        (map-set escrows escrow-id (merge escrow { state: STATE-COMPLETED }))

        (ok true)
    )
)

;; Buyer can request refund if escrow expires without verification
(define-public (refund-expired (escrow-id uint))
    (let
        (
            (escrow (unwrap! (map-get? escrows escrow-id) ERR-ESCROW-NOT-FOUND))
            (buyer (get buyer escrow))
            (amount (get amount escrow))
        )
        ;; Only buyer can request refund
        (asserts! (is-eq tx-sender buyer) ERR-NOT-BUYER)
        ;; Must be funded but not yet verified
        (asserts! (is-eq (get state escrow) STATE-FUNDED) ERR-INVALID-STATE)
        ;; Must be expired
        (asserts! (> stacks-block-height (get expires-at escrow)) ERR-ESCROW-NOT-EXPIRED)

        ;; Transfer STX back to buyer
        (try! (as-contract (stx-transfer? amount tx-sender buyer)))

        ;; Update escrow state
        (map-set escrows escrow-id (merge escrow { state: STATE-REFUNDED }))

        (ok true)
    )
)

;; Raise a dispute (buyer or seller can dispute)
(define-public (raise-dispute (escrow-id uint))
    (let
        (
            (escrow (unwrap! (map-get? escrows escrow-id) ERR-ESCROW-NOT-FOUND))
        )
        ;; Only buyer or seller can dispute
        (asserts! (or
            (is-eq tx-sender (get buyer escrow))
            (is-eq tx-sender (get seller escrow)))
            ERR-NOT-AUTHORIZED)
        ;; Can only dispute funded escrows
        (asserts! (is-eq (get state escrow) STATE-FUNDED) ERR-INVALID-STATE)

        ;; Update escrow state
        (map-set escrows escrow-id (merge escrow { state: STATE-DISPUTED }))

        (ok true)
    )
)

;; Resolve dispute (verifier decides outcome)
(define-public (resolve-dispute (escrow-id uint) (refund-buyer bool))
    (let
        (
            (escrow (unwrap! (map-get? escrows escrow-id) ERR-ESCROW-NOT-FOUND))
            (amount (get amount escrow))
            (recipient (if refund-buyer (get buyer escrow) (get seller escrow)))
        )
        ;; Only verifier can resolve disputes
        (asserts! (is-eq tx-sender (get verifier escrow)) ERR-NOT-VERIFIER)
        ;; Must be in disputed state
        (asserts! (is-eq (get state escrow) STATE-DISPUTED) ERR-INVALID-STATE)

        ;; Transfer STX to winner
        (try! (as-contract (stx-transfer? amount tx-sender recipient)))

        ;; Update escrow state
        (map-set escrows escrow-id (merge escrow {
            state: (if refund-buyer STATE-REFUNDED STATE-COMPLETED)
        }))

        (ok true)
    )
)

;; Cancel unfunded escrow
(define-public (cancel-escrow (escrow-id uint))
    (let
        (
            (escrow (unwrap! (map-get? escrows escrow-id) ERR-ESCROW-NOT-FOUND))
        )
        ;; Only buyer can cancel
        (asserts! (is-eq tx-sender (get buyer escrow)) ERR-NOT-BUYER)
        ;; Can only cancel if not yet funded
        (asserts! (is-eq (get state escrow) STATE-CREATED) ERR-INVALID-STATE)

        ;; Update escrow state
        (map-set escrows escrow-id (merge escrow { state: STATE-CANCELLED }))

        (ok true)
    )
)

;; Admin function to update default expiry
(define-public (set-default-expiry (blocks uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (asserts! (> blocks u0) ERR-INVALID-AMOUNT)
        (var-set default-expiry-blocks blocks)
        (ok true)
    )
)

;; read only functions

;; Get escrow details
(define-read-only (get-escrow (escrow-id uint))
    (map-get? escrows escrow-id)
)

;; Get escrow state
(define-read-only (get-escrow-state (escrow-id uint))
    (match (map-get? escrows escrow-id)
        escrow (ok (get state escrow))
        ERR-ESCROW-NOT-FOUND
    )
)

;; Get all escrows for a user
(define-read-only (get-user-escrows (user principal))
    (default-to (list) (map-get? user-escrows user))
)

;; Get current escrow nonce (total escrows created)
(define-read-only (get-escrow-count)
    (var-get escrow-nonce)
)

;; Get default expiry blocks
(define-read-only (get-default-expiry)
    (var-get default-expiry-blocks)
)

;; Check if escrow is expired
(define-read-only (is-expired (escrow-id uint))
    (match (map-get? escrows escrow-id)
        escrow (ok (> stacks-block-height (get expires-at escrow)))
        ERR-ESCROW-NOT-FOUND
    )
)

;; Get state name as string
(define-read-only (get-state-name (state uint))
    (if (is-eq state STATE-CREATED) "created"
        (if (is-eq state STATE-FUNDED) "funded"
            (if (is-eq state STATE-VERIFIED) "verified"
                (if (is-eq state STATE-COMPLETED) "completed"
                    (if (is-eq state STATE-DISPUTED) "disputed"
                        (if (is-eq state STATE-REFUNDED) "refunded"
                            (if (is-eq state STATE-CANCELLED) "cancelled"
                                "unknown")))))))
)

;; private functions

;; Helper to update user escrow lists
(define-private (update-user-escrows (user principal) (escrow-id uint))
    (let
        (
            (current-list (default-to (list) (map-get? user-escrows user)))
        )
        (map-set user-escrows user (unwrap-panic (as-max-len? (append current-list escrow-id) u50)))
    )
)
