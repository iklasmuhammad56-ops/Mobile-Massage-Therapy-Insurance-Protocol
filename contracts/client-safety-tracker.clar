;; client-safety-tracker
;; Client safety monitoring and injury prevention during mobile sessions contract

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_OWNER (err u200))
(define-constant ERR_CLIENT_NOT_FOUND (err u201))
(define-constant ERR_SESSION_NOT_FOUND (err u202))
(define-constant ERR_UNAUTHORIZED (err u203))
(define-constant ERR_INVALID_RISK_LEVEL (err u204))
(define-constant ERR_SESSION_ALREADY_STARTED (err u205))
(define-constant ERR_SESSION_NOT_ACTIVE (err u206))
(define-constant ERR_INCIDENT_NOT_FOUND (err u207))

;; Risk level constants
(define-constant RISK_LOW "low")
(define-constant RISK_MEDIUM "medium")
(define-constant RISK_HIGH "high")
(define-constant RISK_CRITICAL "critical")

;; Session status constants
(define-constant SESSION_SCHEDULED "scheduled")
(define-constant SESSION_ACTIVE "active")
(define-constant SESSION_COMPLETED "completed")
(define-constant SESSION_CANCELLED "cancelled")
(define-constant SESSION_INCIDENT "incident")

;; Incident severity constants
(define-constant SEVERITY_MINOR "minor")
(define-constant SEVERITY_MODERATE "moderate")
(define-constant SEVERITY_MAJOR "major")
(define-constant SEVERITY_CRITICAL "critical")

;; data maps and vars
(define-map client-profiles
  { client-id: (string-ascii 32) }
  {
    client-address: principal,
    name: (string-ascii 100),
    age: uint,
    medical-conditions: (string-ascii 500),
    allergies: (string-ascii 300),
    risk-level: (string-ascii 20),
    emergency-contact: (string-ascii 100),
    consent-given: bool,
    created-date: uint,
    last-updated: uint
  }
)

(define-map therapy-sessions
  { session-id: (string-ascii 32) }
  {
    client-id: (string-ascii 32),
    therapist: principal,
    session-date: uint,
    location: (string-ascii 200),
    duration: uint,
    therapy-type: (string-ascii 50),
    pre-session-checklist: bool,
    vital-signs-recorded: bool,
    safety-protocols-followed: bool,
    status: (string-ascii 20),
    notes: (string-ascii 1000),
    completed-date: uint
  }
)

(define-map safety-incidents
  { incident-id: (string-ascii 32) }
  {
    session-id: (string-ascii 32),
    client-id: (string-ascii 32),
    therapist: principal,
    incident-type: (string-ascii 100),
    severity: (string-ascii 20),
    description: (string-ascii 1000),
    immediate-action-taken: (string-ascii 500),
    medical-attention-required: bool,
    timestamp: uint,
    resolved: bool,
    follow-up-required: bool
  }
)

(define-map vital-signs
  { session-id: (string-ascii 32), timestamp: uint }
  {
    blood-pressure-systolic: uint,
    blood-pressure-diastolic: uint,
    heart-rate: uint,
    temperature: uint,
    pain-level: uint,
    stress-level: uint,
    comfort-level: uint,
    recorded-by: principal
  }
)

(define-map authorized-therapists
  { therapist-address: principal }
  { 
    authorized: bool,
    certification-level: (string-ascii 50),
    specializations: (string-ascii 200)
  }
)

;; Counter for unique IDs
(define-data-var client-count uint u0)
(define-data-var session-count uint u0)
(define-data-var incident-count uint u0)

;; private functions
(define-private (is-authorized-therapist (therapist principal))
  (default-to false (get authorized (map-get? authorized-therapists { therapist-address: therapist })))
)

(define-private (validate-risk-level (risk-level (string-ascii 20)))
  (or
    (is-eq risk-level RISK_LOW)
    (is-eq risk-level RISK_MEDIUM)
    (is-eq risk-level RISK_HIGH)
    (is-eq risk-level RISK_CRITICAL)
  )
)

(define-private (validate-session-status (status (string-ascii 20)))
  (or
    (is-eq status SESSION_SCHEDULED)
    (is-eq status SESSION_ACTIVE)
    (is-eq status SESSION_COMPLETED)
    (is-eq status SESSION_CANCELLED)
    (is-eq status SESSION_INCIDENT)
  )
)

(define-private (validate-incident-severity (severity (string-ascii 20)))
  (or
    (is-eq severity SEVERITY_MINOR)
    (is-eq severity SEVERITY_MODERATE)
    (is-eq severity SEVERITY_MAJOR)
    (is-eq severity SEVERITY_CRITICAL)
  )
)

(define-private (generate-client-id (count uint))
  (let
    (
      (count-str (int-to-ascii count))
      (truncated-count (as-max-len? count-str u30))
      (final-id (concat "CL" (unwrap-panic truncated-count)))
    )
    (unwrap-panic (as-max-len? final-id u32))
  )
)

(define-private (generate-session-id (count uint))
  (let
    (
      (count-str (int-to-ascii count))
      (truncated-count (as-max-len? count-str u30))
      (final-id (concat "SS" (unwrap-panic truncated-count)))
    )
    (unwrap-panic (as-max-len? final-id u32))
  )
)

(define-private (generate-incident-id (count uint))
  (let
    (
      (count-str (int-to-ascii count))
      (truncated-count (as-max-len? count-str u29))
      (final-id (concat "INC" (unwrap-panic truncated-count)))
    )
    (unwrap-panic (as-max-len? final-id u32))
  )
)

;; public functions

;; Register new client
(define-public (register-client
  (name (string-ascii 100))
  (age uint)
  (medical-conditions (string-ascii 500))
  (allergies (string-ascii 300))
  (emergency-contact (string-ascii 100))
  )
  (let
    (
      (new-count (+ (var-get client-count) u1))
      (client-id (generate-client-id new-count))
      (risk-level (if (> (len medical-conditions) u100) RISK_HIGH RISK_LOW))
    )
    (map-set client-profiles
      { client-id: client-id }
      {
        client-address: tx-sender,
        name: name,
        age: age,
        medical-conditions: medical-conditions,
        allergies: allergies,
        risk-level: risk-level,
        emergency-contact: emergency-contact,
        consent-given: true,
        created-date: stacks-block-height,
        last-updated: stacks-block-height
      }
    )
    
    (var-set client-count new-count)
    (ok client-id)
  )
)

;; Schedule therapy session
(define-public (schedule-session
  (client-id (string-ascii 32))
  (session-date uint)
  (location (string-ascii 200))
  (duration uint)
  (therapy-type (string-ascii 50))
  )
  (let
    (
      (new-count (+ (var-get session-count) u1))
      (session-id (generate-session-id new-count))
      (client-data (unwrap! (map-get? client-profiles { client-id: client-id }) ERR_CLIENT_NOT_FOUND))
    )
    (asserts! (is-authorized-therapist tx-sender) ERR_UNAUTHORIZED)
    
    (map-set therapy-sessions
      { session-id: session-id }
      {
        client-id: client-id,
        therapist: tx-sender,
        session-date: session-date,
        location: location,
        duration: duration,
        therapy-type: therapy-type,
        pre-session-checklist: false,
        vital-signs-recorded: false,
        safety-protocols-followed: false,
        status: SESSION_SCHEDULED,
        notes: "",
        completed-date: u0
      }
    )
    
    (var-set session-count new-count)
    (ok session-id)
  )
)

;; Start therapy session
(define-public (start-session
  (session-id (string-ascii 32))
  (pre-checklist-completed bool)
  )
  (let
    (
      (session-data (unwrap! (map-get? therapy-sessions { session-id: session-id }) ERR_SESSION_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get therapist session-data)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status session-data) SESSION_SCHEDULED) ERR_SESSION_ALREADY_STARTED)
    
    (map-set therapy-sessions
      { session-id: session-id }
      (merge session-data {
        status: SESSION_ACTIVE,
        pre-session-checklist: pre-checklist-completed
      })
    )
    
    (ok true)
  )
)

;; Record vital signs during session
(define-public (record-vital-signs
  (session-id (string-ascii 32))
  (bp-systolic uint)
  (bp-diastolic uint)
  (heart-rate uint)
  (temperature uint)
  (pain-level uint)
  (stress-level uint)
  (comfort-level uint)
  )
  (let
    (
      (session-data (unwrap! (map-get? therapy-sessions { session-id: session-id }) ERR_SESSION_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get therapist session-data)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status session-data) SESSION_ACTIVE) ERR_SESSION_NOT_ACTIVE)
    
    (map-set vital-signs
      { session-id: session-id, timestamp: stacks-block-height }
      {
        blood-pressure-systolic: bp-systolic,
        blood-pressure-diastolic: bp-diastolic,
        heart-rate: heart-rate,
        temperature: temperature,
        pain-level: pain-level,
        stress-level: stress-level,
        comfort-level: comfort-level,
        recorded-by: tx-sender
      }
    )
    
    (map-set therapy-sessions
      { session-id: session-id }
      (merge session-data { vital-signs-recorded: true })
    )
    
    (ok true)
  )
)

;; Report safety incident
(define-public (report-incident
  (session-id (string-ascii 32))
  (incident-type (string-ascii 100))
  (severity (string-ascii 20))
  (description (string-ascii 1000))
  (immediate-action (string-ascii 500))
  (medical-attention-required bool)
  )
  (let
    (
      (new-incident-count (+ (var-get incident-count) u1))
      (incident-id (generate-incident-id new-incident-count))
      (session-data (unwrap! (map-get? therapy-sessions { session-id: session-id }) ERR_SESSION_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get therapist session-data)) ERR_UNAUTHORIZED)
    (asserts! (validate-incident-severity severity) (err u208))
    
    (map-set safety-incidents
      { incident-id: incident-id }
      {
        session-id: session-id,
        client-id: (get client-id session-data),
        therapist: tx-sender,
        incident-type: incident-type,
        severity: severity,
        description: description,
        immediate-action-taken: immediate-action,
        medical-attention-required: medical-attention-required,
        timestamp: stacks-block-height,
        resolved: false,
        follow-up-required: true
      }
    )
    
    ;; Update session status to incident
    (map-set therapy-sessions
      { session-id: session-id }
      (merge session-data { status: SESSION_INCIDENT })
    )
    
    (var-set incident-count new-incident-count)
    (ok incident-id)
  )
)

;; Complete therapy session
(define-public (complete-session
  (session-id (string-ascii 32))
  (safety-protocols-followed bool)
  (session-notes (string-ascii 1000))
  )
  (let
    (
      (session-data (unwrap! (map-get? therapy-sessions { session-id: session-id }) ERR_SESSION_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender (get therapist session-data)) ERR_UNAUTHORIZED)
    (asserts! (or (is-eq (get status session-data) SESSION_ACTIVE) 
                  (is-eq (get status session-data) SESSION_INCIDENT)) ERR_SESSION_NOT_ACTIVE)
    
    (map-set therapy-sessions
      { session-id: session-id }
      (merge session-data {
        status: SESSION_COMPLETED,
        safety-protocols-followed: safety-protocols-followed,
        notes: session-notes,
        completed-date: stacks-block-height
      })
    )
    
    (ok true)
  )
)

;; Authorize therapist
(define-public (authorize-therapist
  (therapist-address principal)
  (certification-level (string-ascii 50))
  (specializations (string-ascii 200))
  )
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_OWNER)
    (map-set authorized-therapists
      { therapist-address: therapist-address }
      {
        authorized: true,
        certification-level: certification-level,
        specializations: specializations
      }
    )
    (ok true)
  )
)

;; Resolve incident
(define-public (resolve-incident
  (incident-id (string-ascii 32))
  (follow-up-required bool)
  )
  (let
    (
      (incident-data (unwrap! (map-get? safety-incidents { incident-id: incident-id }) ERR_INCIDENT_NOT_FOUND))
    )
    (asserts! (or (is-eq tx-sender (get therapist incident-data)) 
                  (is-eq tx-sender CONTRACT_OWNER)) ERR_UNAUTHORIZED)
    
    (map-set safety-incidents
      { incident-id: incident-id }
      (merge incident-data {
        resolved: true,
        follow-up-required: follow-up-required
      })
    )
    
    (ok true)
  )
)

;; read only functions

;; Get client profile
(define-read-only (get-client-profile (client-id (string-ascii 32)))
  (map-get? client-profiles { client-id: client-id })
)

;; Get session details
(define-read-only (get-session-details (session-id (string-ascii 32)))
  (map-get? therapy-sessions { session-id: session-id })
)

;; Get incident details
(define-read-only (get-incident-details (incident-id (string-ascii 32)))
  (map-get? safety-incidents { incident-id: incident-id })
)

;; Get vital signs
(define-read-only (get-vital-signs (session-id (string-ascii 32)) (timestamp uint))
  (map-get? vital-signs { session-id: session-id, timestamp: timestamp })
)

;; Check if therapist is authorized
(define-read-only (is-therapist-authorized (therapist-address principal))
  (is-authorized-therapist therapist-address)
)

;; Get client count
(define-read-only (get-client-count)
  (var-get client-count)
)

;; Get session count
(define-read-only (get-session-count)
  (var-get session-count)
)

;; Get incident count
(define-read-only (get-incident-count)
  (var-get incident-count)
)
