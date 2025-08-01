;; Power Grid Reliability Management Contract
;; Coordinates maintenance to prevent electrical outages and brownouts

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u400))
(define-constant ERR-COMPONENT-NOT-FOUND (err u401))
(define-constant ERR-INVALID-DATA (err u402))
(define-constant ERR-ALREADY-EXISTS (err u403))

;; Data Variables
(define-data-var next-component-id uint u1)
(define-data-var total-components uint u0)
(define-data-var grid-stability-score uint u100)

;; Data Maps
(define-map grid-components uint {
  name: (string-ascii 100),
  component-type: (string-ascii 30),
  capacity-mw: uint,
  installation-date: uint,
  last-maintenance: uint,
  operational-status: (string-ascii 20),
  reliability-score: uint
})

(define-map power-readings uint {
  component-id: uint,
  timestamp: uint,
  voltage: uint,
  current: uint,
  frequency: uint,
  power-factor: uint
})

(define-map maintenance-schedule uint {
  component-id: uint,
  maintenance-type: (string-ascii 40),
  scheduled-date: uint,
  priority: uint,
  estimated-duration: uint,
  completed: bool
})

(define-map outage-incidents uint {
  component-id: uint,
  timestamp: uint,
  outage-type: (string-ascii 30),
  affected-customers: uint,
  duration-minutes: uint,
  cause: (string-ascii 100)
})

;; Private Functions
(define-private (is-authorized)
  (is-eq tx-sender CONTRACT-OWNER))

(define-private (calculate-reliability-score (voltage uint) (frequency uint) (age uint) (last-maintenance-days uint))
  (let ((base-score u100)
        (voltage-penalty (if (or (< voltage u220) (> voltage u240)) u20 u0))
        (frequency-penalty (if (or (< frequency u59) (> frequency u61)) u15 u0))
        (age-penalty (if (> age u20) (* (- age u20) u2) u0))
        (maintenance-penalty (if (> last-maintenance-days u365) u25 u0)))
    (if (>= (+ voltage-penalty frequency-penalty age-penalty maintenance-penalty) base-score)
        u0
        (- base-score (+ voltage-penalty frequency-penalty age-penalty maintenance-penalty)))))

(define-private (update-grid-stability)
  (let ((total-score u0)
        (component-count (var-get total-components)))
    ;; Simplified calculation - would iterate through all components in real implementation
    (var-set grid-stability-score (if (> component-count u0) (/ total-score component-count) u100))))

;; Public Functions
(define-public (register-component (name (string-ascii 100)) (component-type (string-ascii 30)) (capacity uint) (installation-date uint))
  (let ((component-id (var-get next-component-id)))
    (asserts! (is-authorized) ERR-NOT-AUTHORIZED)
    (asserts! (> (len name) u0) ERR-INVALID-DATA)
    (asserts! (> capacity u0) ERR-INVALID-DATA)
    (asserts! (> installation-date u1950) ERR-INVALID-DATA)

    (map-set grid-components component-id {
      name: name,
      component-type: component-type,
      capacity-mw: capacity,
      installation-date: installation-date,
      last-maintenance: installation-date,
      operational-status: "online",
      reliability-score: u100
    })

    (var-set next-component-id (+ component-id u1))
    (var-set total-components (+ (var-get total-components) u1))
    (ok component-id)))

(define-public (record-power-reading (component-id uint) (voltage uint) (current uint) (frequency uint) (power-factor uint))
  (let ((component (map-get? grid-components component-id))
        (current-time block-height))
    (asserts! (is-some component) ERR-COMPONENT-NOT-FOUND)
    (asserts! (and (<= voltage u500) (<= current u1000) (<= frequency u70) (<= power-factor u100)) ERR-INVALID-DATA)

    (map-set power-readings current-time {
      component-id: component-id,
      timestamp: current-time,
      voltage: voltage,
      current: current,
      frequency: frequency,
      power-factor: power-factor
    })

    ;; Update reliability score
    (let ((component-data (unwrap-panic component))
          (component-age (- u2024 (get installation-date component-data)))
          (days-since-maintenance (/ (- current-time (get last-maintenance component-data)) u144)) ;; Approximate days
          (new-score (calculate-reliability-score voltage frequency component-age days-since-maintenance)))

      (map-set grid-components component-id (merge component-data {reliability-score: new-score}))

      ;; Schedule maintenance if reliability is low
      (if (< new-score u40)
          (map-set maintenance-schedule (+ current-time u1000) {
            component-id: component-id,
            maintenance-type: "preventive-maintenance",
            scheduled-date: (+ current-time u1000),
            priority: u3,
            estimated-duration: u480,
            completed: false
          })
          true)

      ;; Update overall grid stability
      (update-grid-stability))

    (ok true)))

(define-public (report-outage (component-id uint) (outage-type (string-ascii 30)) (affected-customers uint) (cause (string-ascii 100)))
  (let ((component (map-get? grid-components component-id))
        (current-time block-height))
    (asserts! (is-authorized) ERR-NOT-AUTHORIZED)
    (asserts! (is-some component) ERR-COMPONENT-NOT-FOUND)

    (map-set outage-incidents current-time {
      component-id: component-id,
      timestamp: current-time,
      outage-type: outage-type,
      affected-customers: affected-customers,
      duration-minutes: u0,
      cause: cause
    })

    ;; Update component status
    (let ((component-data (unwrap-panic component)))
      (map-set grid-components component-id (merge component-data {
        operational-status: "offline",
        reliability-score: u0
      })))

    (ok true)))

(define-public (resolve-outage (incident-timestamp uint) (duration-minutes uint))
  (let ((incident (map-get? outage-incidents incident-timestamp)))
    (asserts! (is-authorized) ERR-NOT-AUTHORIZED)
    (asserts! (is-some incident) ERR-COMPONENT-NOT-FOUND)

    (let ((incident-data (unwrap-panic incident)))
      (map-set outage-incidents incident-timestamp (merge incident-data {duration-minutes: duration-minutes}))

      ;; Restore component status
      (let ((component-id (get component-id incident-data))
            (component (unwrap-panic (map-get? grid-components component-id))))
        (map-set grid-components component-id (merge component {
          operational-status: "online",
          reliability-score: u80
        }))))

    (ok true)))

(define-public (complete-maintenance (scheduled-date uint))
  (let ((maintenance (map-get? maintenance-schedule scheduled-date)))
    (asserts! (is-authorized) ERR-NOT-AUTHORIZED)
    (asserts! (is-some maintenance) ERR-COMPONENT-NOT-FOUND)

    (let ((maintenance-data (unwrap-panic maintenance)))
      (map-set maintenance-schedule scheduled-date (merge maintenance-data {completed: true}))

      ;; Update component maintenance date and reliability
      (let ((component-id (get component-id maintenance-data))
            (component (unwrap-panic (map-get? grid-components component-id))))
        (map-set grid-components component-id (merge component {
          last-maintenance: block-height,
          reliability-score: u100,
          operational-status: "online"
        }))))

    (ok true)))

;; Read-only Functions
(define-read-only (get-component (component-id uint))
  (map-get? grid-components component-id))

(define-read-only (get-power-reading (timestamp uint))
  (map-get? power-readings timestamp))

(define-read-only (get-maintenance-schedule (scheduled-date uint))
  (map-get? maintenance-schedule scheduled-date))

(define-read-only (get-outage-incident (timestamp uint))
  (map-get? outage-incidents timestamp))

(define-read-only (get-grid-stability-score)
  (var-get grid-stability-score))

(define-read-only (get-total-components)
  (var-get total-components))
