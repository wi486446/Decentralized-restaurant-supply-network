;; Restaurant Supply Aggregator Smart Contract
;; Consolidates orders from restaurants, negotiates pricing with suppliers,
;; manages deliveries, tracks inventory, and distributes cost savings

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-registered (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-insufficient-balance (err u104))
(define-constant err-invalid-amount (err u105))
(define-constant err-order-not-pending (err u106))
(define-constant err-delivery-not-found (err u107))
(define-constant err-invalid-status (err u108))

;; Data Variables
(define-data-var restaurant-count uint u0)
(define-data-var supplier-count uint u0)
(define-data-var order-count uint u0)
(define-data-var delivery-count uint u0)
(define-data-var platform-fee-percentage uint u2) ;; 2% platform fee
(define-data-var total-savings-distributed uint u0)

;; Data Maps
(define-map restaurants
  principal
  {
    name: (string-ascii 100),
    registered-at: uint,
    total-orders: uint,
    total-spent: uint,
    savings-earned: uint,
    active: bool
  }
)

(define-map suppliers
  principal
  {
    name: (string-ascii 100),
    registered-at: uint,
    total-deliveries: uint,
    rating: uint,
    total-revenue: uint,
    active: bool
  }
)

(define-map orders
  uint
  {
    restaurant: principal,
    supplier: principal,
    product-name: (string-ascii 100),
    quantity: uint,
    unit-price: uint,
    total-amount: uint,
    status: (string-ascii 20),
    created-at: uint,
    consolidated: bool
  }
)

(define-map deliveries
  uint
  {
    order-id: uint,
    supplier: principal,
    restaurant: principal,
    scheduled-time: uint,
    delivered-time: uint,
    status: (string-ascii 20),
    delivery-fee: uint
  }
)

(define-map inventory
  { restaurant: principal, product: (string-ascii 100) }
  {
    quantity: uint,
    min-threshold: uint,
    last-updated: uint,
    reorder-pending: bool
  }
)

(define-map consolidated-pricing
  { supplier: principal, product: (string-ascii 100) }
  {
    base-price: uint,
    bulk-discount-rate: uint,
    min-quantity-for-discount: uint
  }
)

;; Read-only functions
(define-read-only (get-restaurant (restaurant-addr principal))
  (map-get? restaurants restaurant-addr)
)

(define-read-only (get-supplier (supplier-addr principal))
  (map-get? suppliers supplier-addr)
)

(define-read-only (get-order (order-id uint))
  (map-get? orders order-id)
)

(define-read-only (get-delivery (delivery-id uint))
  (map-get? deliveries delivery-id)
)

(define-read-only (get-inventory (restaurant-addr principal) (product (string-ascii 100)))
  (map-get? inventory { restaurant: restaurant-addr, product: product })
)

(define-read-only (get-pricing (supplier-addr principal) (product (string-ascii 100)))
  (map-get? consolidated-pricing { supplier: supplier-addr, product: product })
)

(define-read-only (get-restaurant-count)
  (ok (var-get restaurant-count))
)

(define-read-only (get-supplier-count)
  (ok (var-get supplier-count))
)

(define-read-only (get-order-count)
  (ok (var-get order-count))
)

(define-read-only (get-platform-fee)
  (ok (var-get platform-fee-percentage))
)

(define-read-only (get-total-savings-distributed)
  (ok (var-get total-savings-distributed))
)

(define-read-only (calculate-bulk-price (base-price uint) (quantity uint) (discount-rate uint) (min-qty uint))
  (ok
    (if (>= quantity min-qty)
      (- base-price (/ (* base-price discount-rate) u100))
      base-price
    )
  )
)

;; Public functions
(define-public (register-restaurant (name (string-ascii 100)))
  (let
    (
      (restaurant-addr tx-sender)
    )
    (asserts! (is-none (map-get? restaurants restaurant-addr)) err-already-registered)
    (map-set restaurants restaurant-addr
      {
        name: name,
        registered-at: block-height,
        total-orders: u0,
        total-spent: u0,
        savings-earned: u0,
        active: true
      }
    )
    (var-set restaurant-count (+ (var-get restaurant-count) u1))
    (ok true)
  )
)

(define-public (register-supplier (name (string-ascii 100)))
  (let
    (
      (supplier-addr tx-sender)
    )
    (asserts! (is-none (map-get? suppliers supplier-addr)) err-already-registered)
    (map-set suppliers supplier-addr
      {
        name: name,
        registered-at: block-height,
        total-deliveries: u0,
        rating: u100,
        total-revenue: u0,
        active: true
      }
    )
    (var-set supplier-count (+ (var-get supplier-count) u1))
    (ok true)
  )
)

(define-public (submit-order
  (supplier principal)
  (product-name (string-ascii 100))
  (quantity uint)
  (unit-price uint)
  )
  (let
    (
      (restaurant-addr tx-sender)
      (order-id (+ (var-get order-count) u1))
      (total-amount (* quantity unit-price))
      (restaurant-data (unwrap! (map-get? restaurants restaurant-addr) err-not-found))
    )
    (asserts! (> quantity u0) err-invalid-amount)
    (asserts! (> unit-price u0) err-invalid-amount)
    (asserts! (is-some (map-get? suppliers supplier)) err-not-found)
    
    (map-set orders order-id
      {
        restaurant: restaurant-addr,
        supplier: supplier,
        product-name: product-name,
        quantity: quantity,
        unit-price: unit-price,
        total-amount: total-amount,
        status: "pending",
        created-at: block-height,
        consolidated: false
      }
    )
    
    (map-set restaurants restaurant-addr
      (merge restaurant-data
        {
          total-orders: (+ (get total-orders restaurant-data) u1),
          total-spent: (+ (get total-spent restaurant-data) total-amount)
        }
      )
    )
    
    (var-set order-count order-id)
    (ok order-id)
  )
)

(define-public (consolidate-order (order-id uint))
  (let
    (
      (order-data (unwrap! (map-get? orders order-id) err-not-found))
    )
    (asserts! (is-eq (get status order-data) "pending") err-order-not-pending)
    (asserts! (is-eq contract-owner tx-sender) err-owner-only)
    
    (map-set orders order-id
      (merge order-data { consolidated: true, status: "consolidated" })
    )
    (ok true)
  )
)

(define-public (set-bulk-pricing
  (product (string-ascii 100))
  (base-price uint)
  (discount-rate uint)
  (min-quantity uint)
  )
  (let
    (
      (supplier-addr tx-sender)
    )
    (asserts! (is-some (map-get? suppliers supplier-addr)) err-unauthorized)
    (asserts! (> base-price u0) err-invalid-amount)
    (asserts! (<= discount-rate u100) err-invalid-amount)
    
    (map-set consolidated-pricing
      { supplier: supplier-addr, product: product }
      {
        base-price: base-price,
        bulk-discount-rate: discount-rate,
        min-quantity-for-discount: min-quantity
      }
    )
    (ok true)
  )
)

(define-public (schedule-delivery
  (order-id uint)
  (scheduled-time uint)
  (delivery-fee uint)
  )
  (let
    (
      (order-data (unwrap! (map-get? orders order-id) err-not-found))
      (delivery-id (+ (var-get delivery-count) u1))
      (supplier-addr tx-sender)
    )
    (asserts! (is-eq (get supplier order-data) supplier-addr) err-unauthorized)
    (asserts! (is-eq (get status order-data) "consolidated") err-invalid-status)
    
    (map-set deliveries delivery-id
      {
        order-id: order-id,
        supplier: supplier-addr,
        restaurant: (get restaurant order-data),
        scheduled-time: scheduled-time,
        delivered-time: u0,
        status: "scheduled",
        delivery-fee: delivery-fee
      }
    )
    
    (map-set orders order-id
      (merge order-data { status: "scheduled" })
    )
    
    (var-set delivery-count delivery-id)
    (ok delivery-id)
  )
)

(define-public (complete-delivery (delivery-id uint))
  (let
    (
      (delivery-data (unwrap! (map-get? deliveries delivery-id) err-delivery-not-found))
      (supplier-addr tx-sender)
      (supplier-data (unwrap! (map-get? suppliers supplier-addr) err-not-found))
      (order-data (unwrap! (map-get? orders (get order-id delivery-data)) err-not-found))
    )
    (asserts! (is-eq (get supplier delivery-data) supplier-addr) err-unauthorized)
    (asserts! (is-eq (get status delivery-data) "scheduled") err-invalid-status)
    
    (map-set deliveries delivery-id
      (merge delivery-data
        {
          status: "completed",
          delivered-time: block-height
        }
      )
    )
    
    (map-set orders (get order-id delivery-data)
      (merge order-data { status: "delivered" })
    )
    
    (map-set suppliers supplier-addr
      (merge supplier-data
        {
          total-deliveries: (+ (get total-deliveries supplier-data) u1),
          total-revenue: (+ (get total-revenue supplier-data) (get total-amount order-data))
        }
      )
    )
    
    (ok true)
  )
)

(define-public (update-inventory
  (product (string-ascii 100))
  (quantity uint)
  (min-threshold uint)
  )
  (let
    (
      (restaurant-addr tx-sender)
    )
    (asserts! (is-some (map-get? restaurants restaurant-addr)) err-unauthorized)
    
    (map-set inventory
      { restaurant: restaurant-addr, product: product }
      {
        quantity: quantity,
        min-threshold: min-threshold,
        last-updated: block-height,
        reorder-pending: (< quantity min-threshold)
      }
    )
    (ok true)
  )
)

(define-public (distribute-savings (restaurant-addr principal) (savings-amount uint))
  (let
    (
      (restaurant-data (unwrap! (map-get? restaurants restaurant-addr) err-not-found))
    )
    (asserts! (is-eq contract-owner tx-sender) err-owner-only)
    (asserts! (> savings-amount u0) err-invalid-amount)
    
    (map-set restaurants restaurant-addr
      (merge restaurant-data
        {
          savings-earned: (+ (get savings-earned restaurant-data) savings-amount)
        }
      )
    )
    
    (var-set total-savings-distributed (+ (var-get total-savings-distributed) savings-amount))
    (ok true)
  )
)

(define-public (update-supplier-rating (supplier-addr principal) (new-rating uint))
  (let
    (
      (supplier-data (unwrap! (map-get? suppliers supplier-addr) err-not-found))
    )
    (asserts! (is-eq contract-owner tx-sender) err-owner-only)
    (asserts! (<= new-rating u100) err-invalid-amount)
    
    (map-set suppliers supplier-addr
      (merge supplier-data { rating: new-rating })
    )
    (ok true)
  )
)

(define-public (set-platform-fee (new-fee uint))
  (begin
    (asserts! (is-eq contract-owner tx-sender) err-owner-only)
    (asserts! (<= new-fee u10) err-invalid-amount)
    (var-set platform-fee-percentage new-fee)
    (ok true)
  )
)

(define-public (deactivate-restaurant (restaurant-addr principal))
  (let
    (
      (restaurant-data (unwrap! (map-get? restaurants restaurant-addr) err-not-found))
    )
    (asserts! (is-eq contract-owner tx-sender) err-owner-only)
    (map-set restaurants restaurant-addr
      (merge restaurant-data { active: false })
    )
    (ok true)
  )
)

(define-public (deactivate-supplier (supplier-addr principal))
  (let
    (
      (supplier-data (unwrap! (map-get? suppliers supplier-addr) err-not-found))
    )
    (asserts! (is-eq contract-owner tx-sender) err-owner-only)
    (map-set suppliers supplier-addr
      (merge supplier-data { active: false })
    )
    (ok true)
  )
)


;; title: restaurant-supply-aggregator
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

