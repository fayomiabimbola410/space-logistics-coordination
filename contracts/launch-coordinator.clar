;; Space Launch Coordinator Contract
;; Manages launch scheduling, payload coordination, and resource optimization for space operations

;; title: space-launch-coordinator
;; version: 1.0.0
;; summary: Decentralized space launch coordination and scheduling system

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u1001))
(define-constant ERR-MISSION-NOT-FOUND (err u1002))
(define-constant ERR-INVALID-LAUNCH-WINDOW (err u1003))
(define-constant ERR-PAYLOAD-LIMIT-EXCEEDED (err u1004))
(define-constant ERR-INSUFFICIENT-RESOURCES (err u1005))
(define-constant ERR-MISSION-ALREADY-LAUNCHED (err u1006))
(define-constant ERR-INVALID-PAYLOAD-TYPE (err u1007))
(define-constant ERR-LAUNCH-WINDOW-CONFLICT (err u1008))
(define-constant ERR-OPERATOR-NOT-REGISTERED (err u1009))
(define-constant ERR-INVALID-MISSION-STATUS (err u1010))

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MAX-PAYLOAD-WEIGHT u50000) ;; 50,000 kg
(define-constant MAX-MISSION-DURATION u86400) ;; 24 hours in seconds
(define-constant MIN-LAUNCH-WINDOW u3600) ;; 1 hour minimum window
(define-constant MAX-PAYLOADS-PER-MISSION u20)

;; Mission status constants
(define-constant STATUS-PLANNED u1)
(define-constant STATUS-SCHEDULED u2)
(define-constant STATUS-LAUNCHED u3)
(define-constant STATUS-COMPLETED u4)
(define-constant STATUS-ABORTED u5)

;; Payload type constants
(define-constant PAYLOAD-SATELLITE u1)
(define-constant PAYLOAD-CARGO u2)
(define-constant PAYLOAD-CREW u3)
(define-constant PAYLOAD-EXPERIMENT u4)
(define-constant PAYLOAD-MAINTENANCE u5)

;; Data structures
(define-map operators principal {
    name: (string-ascii 50),
    country: (string-ascii 3),
    authorized: bool,
    missions-completed: uint,
    total-payload-weight: uint,
    last-mission-date: uint,
    safety-rating: uint
})

(define-map missions uint {
    operator: principal,
    name: (string-ascii 100),
    launch-window-start: uint,
    launch-window-end: uint,
    target-orbit: (string-ascii 50),
    total-payload-weight: uint,
    payload-count: uint,
    status: uint,
    priority-level: uint,
    estimated-cost: uint,
    created-at: uint,
    launch-site: (string-ascii 50)
})

(define-map payloads uint {
    mission-id: uint,
    name: (string-ascii 80),
    payload-type: uint,
    weight: uint,
    dimensions: (string-ascii 30),
    destination-orbit: (string-ascii 50),
    customer: principal,
    deployment-sequence: uint,
    special-requirements: (string-ascii 200)
})

(define-map launch-windows uint {
    start-time: uint,
    end-time: uint,
    mission-id: (optional uint),
    reserved-by: (optional principal),
    launch-site: (string-ascii 50),
    weather-conditions: (string-ascii 100)
})

(define-map shared-resources (string-ascii 50) {
    resource-type: (string-ascii 30),
    total-capacity: uint,
    current-usage: uint,
    cost-per-unit: uint,
    managed-by: principal,
    available: bool
})

;; Data variables
(define-data-var mission-counter uint u0)
(define-data-var payload-counter uint u0)
(define-data-var window-counter uint u0)
(define-data-var total-missions-scheduled uint u0)
(define-data-var total-payload-weight-launched uint u0)
(define-data-var emergency-mode bool false)

;; Authorization functions
(define-private (is-operator-authorized (operator principal))
    (match (map-get? operators operator)
        operator-data (get authorized operator-data)
        false
    )
)

(define-private (is-contract-owner)
    (is-eq tx-sender CONTRACT-OWNER)
)

;; Operator management functions
(define-public (register-operator (name (string-ascii 50)) (country (string-ascii 3)))
    (let (
        (operator tx-sender)
    )
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
        (map-set operators operator {
            name: name,
            country: country,
            authorized: true,
            missions-completed: u0,
            total-payload-weight: u0,
            last-mission-date: u0,
            safety-rating: u100
        })
        (ok true)
    )
)

(define-public (deauthorize-operator (operator principal))
    (begin
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
        (map-set operators operator
            (merge (unwrap! (map-get? operators operator) ERR-OPERATOR-NOT-REGISTERED)
                { authorized: false }
            )
        )
        (ok true)
    )
)

;; Mission planning functions
(define-public (create-mission 
    (name (string-ascii 100))
    (launch-window-start uint)
    (launch-window-end uint)
    (target-orbit (string-ascii 50))
    (priority-level uint)
    (estimated-cost uint)
    (launch-site (string-ascii 50))
)
    (let (
        (operator tx-sender)
        (mission-id (+ (var-get mission-counter) u1))
        (current-time block-height)
    )
        (asserts! (is-operator-authorized operator) ERR-OPERATOR-NOT-REGISTERED)
        (asserts! (> launch-window-end launch-window-start) ERR-INVALID-LAUNCH-WINDOW)
        (asserts! (>= (- launch-window-end launch-window-start) MIN-LAUNCH-WINDOW) ERR-INVALID-LAUNCH-WINDOW)
        (asserts! (> launch-window-start current-time) ERR-INVALID-LAUNCH-WINDOW)
        
        ;; Check for window conflicts
        (asserts! (is-none (check-window-conflict launch-window-start launch-window-end launch-site)) ERR-LAUNCH-WINDOW-CONFLICT)
        
        (map-set missions mission-id {
            operator: operator,
            name: name,
            launch-window-start: launch-window-start,
            launch-window-end: launch-window-end,
            target-orbit: target-orbit,
            total-payload-weight: u0,
            payload-count: u0,
            status: STATUS-PLANNED,
            priority-level: priority-level,
            estimated-cost: estimated-cost,
            created-at: current-time,
            launch-site: launch-site
        })
        
        (var-set mission-counter mission-id)
        (var-set total-missions-scheduled (+ (var-get total-missions-scheduled) u1))
        (ok mission-id)
    )
)

;; Payload management functions
(define-public (add-payload
    (mission-id uint)
    (name (string-ascii 80))
    (payload-type uint)
    (weight uint)
    (dimensions (string-ascii 30))
    (destination-orbit (string-ascii 50))
    (customer principal)
    (deployment-sequence uint)
    (special-requirements (string-ascii 200))
)
    (let (
        (payload-id (+ (var-get payload-counter) u1))
        (mission-data (unwrap! (map-get? missions mission-id) ERR-MISSION-NOT-FOUND))
        (current-payload-weight (get total-payload-weight mission-data))
        (current-payload-count (get payload-count mission-data))
    )
        (asserts! (is-operator-authorized tx-sender) ERR-OPERATOR-NOT-REGISTERED)
        (asserts! (is-eq (get operator mission-data) tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get status mission-data) STATUS-PLANNED) ERR-INVALID-MISSION-STATUS)
        (asserts! (<= (+ current-payload-weight weight) MAX-PAYLOAD-WEIGHT) ERR-PAYLOAD-LIMIT-EXCEEDED)
        (asserts! (< current-payload-count MAX-PAYLOADS-PER-MISSION) ERR-PAYLOAD-LIMIT-EXCEEDED)
        (asserts! (and (>= payload-type PAYLOAD-SATELLITE) (<= payload-type PAYLOAD-MAINTENANCE)) ERR-INVALID-PAYLOAD-TYPE)
        
        ;; Add payload
        (map-set payloads payload-id {
            mission-id: mission-id,
            name: name,
            payload-type: payload-type,
            weight: weight,
            dimensions: dimensions,
            destination-orbit: destination-orbit,
            customer: customer,
            deployment-sequence: deployment-sequence,
            special-requirements: special-requirements
        })
        
        ;; Update mission payload info
        (map-set missions mission-id
            (merge mission-data {
                total-payload-weight: (+ current-payload-weight weight),
                payload-count: (+ current-payload-count u1)
            })
        )
        
        (var-set payload-counter payload-id)
        (ok payload-id)
    )
)

;; Launch window management
(define-private (check-window-conflict (start uint) (end uint) (site (string-ascii 50)))
    (let (
        (window-id u1) ;; Simplified - in production would iterate through all windows
    )
        ;; Return none if no conflict, some(window-id) if conflict exists
        none
    )
)

(define-public (reserve-launch-window 
    (start-time uint)
    (end-time uint)
    (launch-site (string-ascii 50))
    (weather-conditions (string-ascii 100))
)
    (let (
        (window-id (+ (var-get window-counter) u1))
    )
        (asserts! (is-operator-authorized tx-sender) ERR-OPERATOR-NOT-REGISTERED)
        (asserts! (> end-time start-time) ERR-INVALID-LAUNCH-WINDOW)
        (asserts! (>= (- end-time start-time) MIN-LAUNCH-WINDOW) ERR-INVALID-LAUNCH-WINDOW)
        
        (map-set launch-windows window-id {
            start-time: start-time,
            end-time: end-time,
            mission-id: none,
            reserved-by: (some tx-sender),
            launch-site: launch-site,
            weather-conditions: weather-conditions
        })
        
        (var-set window-counter window-id)
        (ok window-id)
    )
)

;; Resource sharing functions
(define-public (register-shared-resource
    (resource-id (string-ascii 50))
    (resource-type (string-ascii 30))
    (total-capacity uint)
    (cost-per-unit uint)
)
    (begin
        (asserts! (is-operator-authorized tx-sender) ERR-OPERATOR-NOT-REGISTERED)
        (map-set shared-resources resource-id {
            resource-type: resource-type,
            total-capacity: total-capacity,
            current-usage: u0,
            cost-per-unit: cost-per-unit,
            managed-by: tx-sender,
            available: true
        })
        (ok true)
    )
)

(define-public (allocate-resource
    (resource-id (string-ascii 50))
    (usage-amount uint)
    (mission-id uint)
)
    (let (
        (resource-data (unwrap! (map-get? shared-resources resource-id) ERR-INSUFFICIENT-RESOURCES))
        (mission-data (unwrap! (map-get? missions mission-id) ERR-MISSION-NOT-FOUND))
        (current-usage (get current-usage resource-data))
        (total-capacity (get total-capacity resource-data))
    )
        (asserts! (is-operator-authorized tx-sender) ERR-OPERATOR-NOT-REGISTERED)
        (asserts! (is-eq (get operator mission-data) tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (get available resource-data) ERR-INSUFFICIENT-RESOURCES)
        (asserts! (<= (+ current-usage usage-amount) total-capacity) ERR-INSUFFICIENT-RESOURCES)
        
        (map-set shared-resources resource-id
            (merge resource-data {
                current-usage: (+ current-usage usage-amount)
            })
        )
        (ok true)
    )
)

;; Mission status management
(define-public (update-mission-status (mission-id uint) (new-status uint))
    (let (
        (mission-data (unwrap! (map-get? missions mission-id) ERR-MISSION-NOT-FOUND))
        (operator (get operator mission-data))
    )
        (asserts! (or (is-eq tx-sender operator) (is-contract-owner)) ERR-NOT-AUTHORIZED)
        (asserts! (and (>= new-status STATUS-PLANNED) (<= new-status STATUS-ABORTED)) ERR-INVALID-MISSION-STATUS)
        
        (map-set missions mission-id
            (merge mission-data { status: new-status })
        )
        
        ;; Update operator stats if mission completed
        (if (is-eq new-status STATUS-COMPLETED)
            (update-operator-stats operator (get total-payload-weight mission-data))
            (ok true)
        )
    )
)

(define-private (update-operator-stats (operator principal) (payload-weight uint))
    (let (
        (operator-data (unwrap! (map-get? operators operator) ERR-OPERATOR-NOT-REGISTERED))
    )
        (map-set operators operator
            (merge operator-data {
                missions-completed: (+ (get missions-completed operator-data) u1),
                total-payload-weight: (+ (get total-payload-weight operator-data) payload-weight),
                last-mission-date: block-height
            })
        )
        (var-set total-payload-weight-launched 
            (+ (var-get total-payload-weight-launched) payload-weight)
        )
        (ok true)
    )
)

;; Emergency functions
(define-public (declare-emergency-mode)
    (begin
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
        (var-set emergency-mode true)
        (ok true)
    )
)

(define-public (clear-emergency-mode)
    (begin
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
        (var-set emergency-mode false)
        (ok true)
    )
)

(define-public (emergency-abort-mission (mission-id uint))
    (let (
        (mission-data (unwrap! (map-get? missions mission-id) ERR-MISSION-NOT-FOUND))
    )
        (asserts! (or (var-get emergency-mode) (is-contract-owner)) ERR-NOT-AUTHORIZED)
        (asserts! (not (is-eq (get status mission-data) STATUS-COMPLETED)) ERR-INVALID-MISSION-STATUS)
        
        (map-set missions mission-id
            (merge mission-data { status: STATUS-ABORTED })
        )
        (ok true)
    )
)

;; Query functions
(define-read-only (get-mission (mission-id uint))
    (map-get? missions mission-id)
)

(define-read-only (get-payload (payload-id uint))
    (map-get? payloads payload-id)
)

(define-read-only (get-operator (operator principal))
    (map-get? operators operator)
)

(define-read-only (get-launch-window (window-id uint))
    (map-get? launch-windows window-id)
)

(define-read-only (get-shared-resource (resource-id (string-ascii 50)))
    (map-get? shared-resources resource-id)
)

(define-read-only (get-mission-counter)
    (var-get mission-counter)
)

(define-read-only (get-payload-counter)
    (var-get payload-counter)
)

(define-read-only (get-total-missions-scheduled)
    (var-get total-missions-scheduled)
)

(define-read-only (get-total-payload-weight-launched)
    (var-get total-payload-weight-launched)
)

(define-read-only (is-emergency-mode)
    (var-get emergency-mode)
)

;; Calculate optimal launch windows based on mission requirements
(define-read-only (calculate-optimal-launch-cost 
    (payload-weight uint)
    (target-orbit (string-ascii 50))
    (priority-level uint)
)
    (let (
        (base-cost u1000000) ;; Base cost in micro-STX
        (weight-multiplier (/ payload-weight u1000))
        (orbit-multiplier (if (is-eq target-orbit "GEO") u3 u1))
        (priority-multiplier priority-level)
    )
        (* base-cost weight-multiplier orbit-multiplier priority-multiplier)
    )
)

;; Validate mission feasibility
(define-read-only (validate-mission-feasibility
    (payload-weight uint)
    (launch-window-duration uint)
    (target-orbit (string-ascii 50))
)
    (and
        (<= payload-weight MAX-PAYLOAD-WEIGHT)
        (>= launch-window-duration MIN-LAUNCH-WINDOW)
        (<= launch-window-duration MAX-MISSION-DURATION)
        (> (len target-orbit) u0)
    )
)
