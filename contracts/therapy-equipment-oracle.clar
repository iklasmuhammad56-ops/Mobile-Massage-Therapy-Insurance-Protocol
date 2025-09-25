;; therapy-equipment-oracle
;; Mobile massage equipment tracking and transport condition monitoring contract

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_OWNER (err u100))
(define-constant ERR_EQUIPMENT_NOT_FOUND (err u101))
(define-constant ERR_ALREADY_REGISTERED (err u102))
(define-constant ERR_INVALID_STATUS (err u103))
(define-constant ERR_UNAUTHORIZED (err u104))
(define-constant ERR_INVALID_CONDITION (err u105))

;; Equipment status constants
(define-constant STATUS_ACTIVE "active")
(define-constant STATUS_IN_TRANSIT "in-transit")
(define-constant STATUS_DAMAGED "damaged")
(define-constant STATUS_STOLEN "stolen")
(define-constant STATUS_MAINTENANCE "maintenance")

;; Condition constants
(define-constant CONDITION_EXCELLENT "excellent")
(define-constant CONDITION_GOOD "good")
(define-constant CONDITION_FAIR "fair")
(define-constant CONDITION_POOR "poor")
(define-constant CONDITION_DAMAGED "damaged")

;; data maps and vars
(define-map equipment-registry
  { equipment-id: (string-ascii 32) }
  {
    owner: principal,
    equipment-type: (string-ascii 50),
    model: (string-ascii 50),
    serial-number: (string-ascii 50),
    purchase-date: uint,
    value: uint,
    status: (string-ascii 20),
    condition: (string-ascii 20),
    last-location: (string-ascii 100),
    last-updated: uint,
    maintenance-due: uint
  }
)

(define-map equipment-tracking
  { equipment-id: (string-ascii 32), timestamp: uint }
  {
    latitude: (string-ascii 20),
    longitude: (string-ascii 20),
    altitude: (string-ascii 20),
    speed: uint,
    temperature: uint,
    humidity: uint,
    vibration-level: uint,
    battery-level: uint
  }
)

(define-map damage-reports
  { report-id: (string-ascii 32) }
  {
    equipment-id: (string-ascii 32),
    reporter: principal,
    damage-type: (string-ascii 50),
    severity: uint,
    description: (string-ascii 500),
    timestamp: uint,
    estimated-cost: uint,
    verified: bool
  }
)

(define-map authorized-oracles
  { oracle-address: principal }
  { authorized: bool }
)

;; Counter for unique IDs
(define-data-var equipment-count uint u0)
(define-data-var report-count uint u0)

;; private functions
(define-private (is-authorized (caller principal))
  (or
    (is-eq caller CONTRACT_OWNER)
    (default-to false (get authorized (map-get? authorized-oracles { oracle-address: caller })))
  )
)

(define-private (validate-condition (condition (string-ascii 20)))
  (or
    (is-eq condition CONDITION_EXCELLENT)
    (is-eq condition CONDITION_GOOD)
    (is-eq condition CONDITION_FAIR)
    (is-eq condition CONDITION_POOR)
    (is-eq condition CONDITION_DAMAGED)
  )
)

(define-private (validate-status (status (string-ascii 20)))
  (or
    (is-eq status STATUS_ACTIVE)
    (is-eq status STATUS_IN_TRANSIT)
    (is-eq status STATUS_DAMAGED)
    (is-eq status STATUS_STOLEN)
    (is-eq status STATUS_MAINTENANCE)
  )
)

(define-private (generate-equipment-id (count uint))
  (let
    (
      (count-str (int-to-ascii count))
      (truncated-count (as-max-len? count-str u30))
      (final-id (concat "EQ" (unwrap-panic truncated-count)))
    )
    (unwrap-panic (as-max-len? final-id u32))
  )
)

(define-private (generate-report-id (count uint))
  (let
    (
      (count-str (int-to-ascii count))
      (truncated-count (as-max-len? count-str u29))
      (final-id (concat "RPT" (unwrap-panic truncated-count)))
    )
    (unwrap-panic (as-max-len? final-id u32))
  )
)

;; public functions

;; Register new equipment
(define-public (register-equipment 
  (equipment-type (string-ascii 50))
  (model (string-ascii 50))
  (serial-number (string-ascii 50))
  (value uint)
  (condition (string-ascii 20))
  )
  (let
    (
      (new-count (+ (var-get equipment-count) u1))
      (equipment-id (generate-equipment-id new-count))
    )
    (asserts! (validate-condition condition) ERR_INVALID_CONDITION)
    (asserts! (is-none (map-get? equipment-registry { equipment-id: equipment-id })) ERR_ALREADY_REGISTERED)
    
    (map-set equipment-registry
      { equipment-id: equipment-id }
      {
        owner: tx-sender,
        equipment-type: equipment-type,
        model: model,
        serial-number: serial-number,
        purchase-date: stacks-block-height,
        value: value,
        status: STATUS_ACTIVE,
        condition: condition,
        last-location: "unknown",
        last-updated: stacks-block-height,
        maintenance-due: (+ stacks-block-height u52560)
      }
    )
    
    (var-set equipment-count new-count)
    (ok equipment-id)
  )
)

;; Update equipment location and sensor data
(define-public (update-equipment-tracking
  (equipment-id (string-ascii 32))
  (latitude (string-ascii 20))
  (longitude (string-ascii 20))
  (altitude (string-ascii 20))
  (speed uint)
  (temperature uint)
  (humidity uint)
  (vibration-level uint)
  (battery-level uint)
  )
  (let
    (
      (equipment-data (unwrap! (map-get? equipment-registry { equipment-id: equipment-id }) ERR_EQUIPMENT_NOT_FOUND))
      (location-string (concat (concat latitude ",") longitude))
    )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    
    (map-set equipment-tracking
      { equipment-id: equipment-id, timestamp: stacks-block-height }
      {
        latitude: latitude,
        longitude: longitude,
        altitude: altitude,
        speed: speed,
        temperature: temperature,
        humidity: humidity,
        vibration-level: vibration-level,
        battery-level: battery-level
      }
    )
    
    (map-set equipment-registry
      { equipment-id: equipment-id }
      (merge equipment-data {
        last-location: location-string,
        last-updated: stacks-block-height
      })
    )
    
    (ok true)
  )
)

;; Update equipment status
(define-public (update-equipment-status
  (equipment-id (string-ascii 32))
  (new-status (string-ascii 20))
  )
  (let
    (
      (equipment-data (unwrap! (map-get? equipment-registry { equipment-id: equipment-id }) ERR_EQUIPMENT_NOT_FOUND))
    )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    (asserts! (validate-status new-status) ERR_INVALID_STATUS)
    
    (map-set equipment-registry
      { equipment-id: equipment-id }
      (merge equipment-data {
        status: new-status,
        last-updated: stacks-block-height
      })
    )
    
    (ok true)
  )
)

;; Report equipment damage
(define-public (report-damage
  (equipment-id (string-ascii 32))
  (damage-type (string-ascii 50))
  (severity uint)
  (description (string-ascii 500))
  (estimated-cost uint)
  )
  (let
    (
      (new-report-count (+ (var-get report-count) u1))
      (report-id (generate-report-id new-report-count))
      (equipment-data (unwrap! (map-get? equipment-registry { equipment-id: equipment-id }) ERR_EQUIPMENT_NOT_FOUND))
    )
    (asserts! (or (is-eq tx-sender (get owner equipment-data)) (is-authorized tx-sender)) ERR_UNAUTHORIZED)
    (asserts! (<= severity u10) (err u106))
    
    (map-set damage-reports
      { report-id: report-id }
      {
        equipment-id: equipment-id,
        reporter: tx-sender,
        damage-type: damage-type,
        severity: severity,
        description: description,
        timestamp: stacks-block-height,
        estimated-cost: estimated-cost,
        verified: false
      }
    )
    
    (if (>= severity u7)
      (map-set equipment-registry
        { equipment-id: equipment-id }
        (merge equipment-data {
          status: STATUS_DAMAGED,
          condition: CONDITION_DAMAGED,
          last-updated: stacks-block-height
        })
      )
      true
    )
    
    (var-set report-count new-report-count)
    (ok report-id)
  )
)

;; Add authorized oracle
(define-public (add-authorized-oracle (oracle-address principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_OWNER)
    (map-set authorized-oracles
      { oracle-address: oracle-address }
      { authorized: true }
    )
    (ok true)
  )
)

;; Get equipment details
(define-read-only (get-equipment-details (equipment-id (string-ascii 32)))
  (map-get? equipment-registry { equipment-id: equipment-id })
)

;; Get latest tracking data
(define-read-only (get-equipment-tracking (equipment-id (string-ascii 32)) (timestamp uint))
  (map-get? equipment-tracking { equipment-id: equipment-id, timestamp: timestamp })
)

;; Get damage report
(define-read-only (get-damage-report (report-id (string-ascii 32)))
  (map-get? damage-reports { report-id: report-id })
)

;; Check if oracle is authorized
(define-read-only (is-oracle-authorized (oracle-address principal))
  (default-to false (get authorized (map-get? authorized-oracles { oracle-address: oracle-address })))
)

;; Get equipment count
(define-read-only (get-equipment-count)
  (var-get equipment-count)
)
