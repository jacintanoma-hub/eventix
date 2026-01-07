;; Eventix - Fraud-Proof Concert Pass System
;; A blockchain-based ticketing system that provides secure, verifiable concert passes

;; Contract owner
(define-data-var contract-owner principal tx-sender)

;; Contract pause state
(define-data-var contract-paused bool false)

;; Event counter for generating unique event IDs
(define-data-var event-counter uint u0)

;; Ticket counter for generating unique ticket IDs
(define-data-var ticket-counter uint u0)

;; Event data structure
(define-map events uint
  {
    name: (string-ascii 100),
    date: uint,
    venue: (string-ascii 100),
    capacity: uint,
    tickets-sold: uint,
    organizer: principal,
    active: bool,
    created-at: uint
  }
)

;; Ticket data structure
(define-map tickets uint
  {
    event-id: uint,
    owner: principal,
    used: bool,
    created-at: uint,
    price: uint,
    seat-number: (optional uint)
  }
)

;; Mapping to track all tickets for an event
(define-map event-tickets uint (list 1000 uint))

;; Mapping to track tickets owned by a principal
(define-map user-tickets principal (list 100 uint))

;; Error codes
(define-constant ERR-NOT-FOUND u100)
(define-constant ERR-UNAUTHORIZED u101)
(define-constant ERR-CAPACITY-EXCEEDED u102)
(define-constant ERR-TICKET-USED u103)
(define-constant ERR-INVALID-DATE u104)
(define-constant ERR-TRANSFER-NOT-ALLOWED u105)
(define-constant ERR-CONTRACT-PAUSED u106)
(define-constant ERR-INVALID-PRICE u107)
(define-constant ERR-EVENT-INACTIVE u108)

;; Contract pause check
(define-private (is-contract-paused)
  (var-get contract-paused)
)

;; Owner check
(define-private (is-contract-owner (caller principal))
  (is-eq caller (var-get contract-owner))
)

;; Event owner check
(define-private (is-event-organizer (event-id uint) (caller principal))
  (match (map-get? events event-id)
    event (is-eq caller (get organizer event))
    false
  )
)

;; Ticket owner check
(define-private (is-ticket-owner (ticket-id uint) (caller principal))
  (match (map-get? tickets ticket-id)
    ticket (is-eq caller (get owner ticket))
    false
  )
)

;; Get current block height for timestamps
(define-private (get-current-time)
  stacks-block-height
)

;; Create a new event
(define-public (create-event (name (string-ascii 100)) 
                            (date uint) 
                            (venue (string-ascii 100)) 
                            (capacity uint))
  (let (
    (new-event-id (+ (var-get event-counter) u1))
    (current-time (get-current-time))
  )
    ;; Check if contract is paused
    (asserts! (not (is-contract-paused)) (err ERR-CONTRACT-PAUSED))
    
    ;; Validate event date (must be in the future)
    (asserts! (> date current-time) (err ERR-INVALID-DATE))
    
    ;; Validate capacity
    (asserts! (> capacity u0) (err ERR-NOT-FOUND))
    
    ;; Create event
    (map-set events new-event-id
      {
        name: name,
        date: date,
        venue: venue,
        capacity: capacity,
        tickets-sold: u0,
        organizer: tx-sender,
        active: true,
        created-at: current-time
      }
    )
    
    ;; Initialize empty ticket list for this event
    (map-set event-tickets new-event-id (list))
    
    ;; Update event counter
    (var-set event-counter new-event-id)
    
    (ok new-event-id)
  )
)

;; Mint a new ticket for an event
(define-public (mint-ticket (event-id uint) 
                           (recipient principal) 
                           (price uint)
                           (seat-number (optional uint)))
  (let (
    (event-info (unwrap! (map-get? events event-id) (err ERR-NOT-FOUND)))
    (new-ticket-id (+ (var-get ticket-counter) u1))
    (current-time (get-current-time))
    (current-tickets-sold (get tickets-sold event-info))
  )
    ;; Check if contract is paused
    (asserts! (not (is-contract-paused)) (err ERR-CONTRACT-PAUSED))
    
    ;; Check if event exists and is active
    (asserts! (get active event-info) (err ERR-EVENT-INACTIVE))
    
    ;; Check if caller is event organizer
    (asserts! (is-event-organizer event-id tx-sender) (err ERR-UNAUTHORIZED))
    
    ;; Check capacity
    (asserts! (< current-tickets-sold (get capacity event-info)) (err ERR-CAPACITY-EXCEEDED))
    
    ;; Validate price
    (asserts! (> price u0) (err ERR-INVALID-PRICE))
    
    ;; Create ticket
    (map-set tickets new-ticket-id
      {
        event-id: event-id,
        owner: recipient,
        used: false,
        created-at: current-time,
        price: price,
        seat-number: seat-number
      }
    )
    
    ;; Update event tickets sold count
    (map-set events event-id
      (merge event-info { tickets-sold: (+ current-tickets-sold u1) })
    )
    
    ;; Add ticket to event tickets list
    (let (
      (current-event-tickets (default-to (list) (map-get? event-tickets event-id)))
    )
      (map-set event-tickets event-id (unwrap-panic (as-max-len? (append current-event-tickets new-ticket-id) u1000)))
    )
    
    ;; Add ticket to user tickets list
    (let (
      (current-user-tickets (default-to (list) (map-get? user-tickets recipient)))
    )
      (map-set user-tickets recipient (unwrap-panic (as-max-len? (append current-user-tickets new-ticket-id) u100)))
    )
    
    ;; Update ticket counter
    (var-set ticket-counter new-ticket-id)
    
    (ok new-ticket-id)
  )
)

;; Transfer ticket to a new owner
(define-public (transfer-ticket (ticket-id uint) (new-owner principal))
  (let (
    (ticket-info (unwrap! (map-get? tickets ticket-id) (err ERR-NOT-FOUND)))
    (current-owner (get owner ticket-info))
  )
    ;; Check if contract is paused
    (asserts! (not (is-contract-paused)) (err ERR-CONTRACT-PAUSED))
    
    ;; Check if caller is current owner
    (asserts! (is-ticket-owner ticket-id tx-sender) (err ERR-UNAUTHORIZED))
    
    ;; Check if ticket is not used
    (asserts! (not (get used ticket-info)) (err ERR-TICKET-USED))
    
    ;; Update ticket owner
    (map-set tickets ticket-id
      (merge ticket-info { owner: new-owner })
    )
    
    ;; Update user tickets lists (simplified approach)
    ;; Add ticket to new owner's list
    (let (
      (new-owner-tickets (default-to (list) (map-get? user-tickets new-owner)))
    )
      (map-set user-tickets new-owner (unwrap-panic (as-max-len? (append new-owner-tickets ticket-id) u100)))
    )
    
    (ok true)
  )
)

;; Use ticket (mark as used)
(define-public (use-ticket (ticket-id uint))
  (let (
    (ticket-info (unwrap! (map-get? tickets ticket-id) (err ERR-NOT-FOUND)))
  )
    ;; Check if contract is paused
    (asserts! (not (is-contract-paused)) (err ERR-CONTRACT-PAUSED))
    
    ;; Check if caller is ticket owner or event organizer
    (asserts! (or 
                (is-ticket-owner ticket-id tx-sender) 
                (is-event-organizer (get event-id ticket-info) tx-sender)
              ) (err ERR-UNAUTHORIZED))
    
    ;; Check if ticket is not already used
    (asserts! (not (get used ticket-info)) (err ERR-TICKET-USED))
    
    ;; Mark ticket as used
    (map-set tickets ticket-id
      (merge ticket-info { used: true })
    )
    
    (ok true)
  )
)

;; Validate ticket authenticity and status
(define-public (validate-ticket (ticket-id uint))
  (let (
    (ticket-info (unwrap! (map-get? tickets ticket-id) (err ERR-NOT-FOUND)))
    (event-info (unwrap! (map-get? events (get event-id ticket-info)) (err ERR-NOT-FOUND)))
  )
    ;; Return validation result
    (ok {
      valid: true,
      used: (get used ticket-info),
      event-name: (get name event-info),
      owner: (get owner ticket-info),
      event-date: (get date event-info)
    })
  )
)

;; Get event details
(define-read-only (get-event-details (event-id uint))
  (map-get? events event-id)
)

;; Get ticket information
(define-read-only (get-ticket-info (ticket-id uint))
  (map-get? tickets ticket-id)
)

;; Get all tickets for an event
(define-read-only (get-tickets-for-event (event-id uint))
  (map-get? event-tickets event-id)
)

;; Check if ticket is valid (exists and not used)
(define-read-only (is-ticket-valid (ticket-id uint))
  (match (map-get? tickets ticket-id)
    ticket (not (get used ticket))
    false
  )
)

;; Get current owner of a ticket
(define-read-only (get-ticket-owner (ticket-id uint))
  (match (map-get? tickets ticket-id)
    ticket (some (get owner ticket))
    none
  )
)

;; Get tickets owned by a user
(define-read-only (get-user-tickets (user principal))
  (map-get? user-tickets user)
)

;; Get current event counter
(define-read-only (get-event-counter)
  (var-get event-counter)
)

;; Get current ticket counter
(define-read-only (get-ticket-counter)
  (var-get ticket-counter)
)

;; Get contract owner
(define-read-only (get-contract-owner)
  (var-get contract-owner)
)

;; Check if contract is paused
(define-read-only (get-contract-status)
  {
    paused: (var-get contract-paused),
    owner: (var-get contract-owner)
  }
)

;; Administrative function to set new contract owner
(define-public (set-contract-owner (new-owner principal))
  (begin
    (asserts! (is-contract-owner tx-sender) (err ERR-UNAUTHORIZED))
    (var-set contract-owner new-owner)
    (ok true)
  )
)

;; Emergency pause contract
(define-public (pause-contract)
  (begin
    (asserts! (is-contract-owner tx-sender) (err ERR-UNAUTHORIZED))
    (var-set contract-paused true)
    (ok true)
  )
)

;; Resume contract operations
(define-public (resume-contract)
  (begin
    (asserts! (is-contract-owner tx-sender) (err ERR-UNAUTHORIZED))
    (var-set contract-paused false)
    (ok true)
  )
)

;; Deactivate an event (organizer only)
(define-public (deactivate-event (event-id uint))
  (let (
    (event-info (unwrap! (map-get? events event-id) (err ERR-NOT-FOUND)))
  )
    (asserts! (is-event-organizer event-id tx-sender) (err ERR-UNAUTHORIZED))
    (map-set events event-id
      (merge event-info { active: false })
    )
    (ok true)
  )
)

;; title: eventix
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

