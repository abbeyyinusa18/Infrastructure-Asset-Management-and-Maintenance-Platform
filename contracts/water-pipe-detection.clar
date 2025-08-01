;; Water Pipe Leak Detection Contract
;; Identifies water main breaks before they cause major service disruptions

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u300))
(define-constant ERR-PIPE-NOT-FOUND (err u301))
(define-constant ERR-INVALID-DATA (err u302))
(define-constant ERR-ALREADY-EXISTS (err u303))

;; Data Variables
(define-data-var next-pipe-id uint u1)
(define-data-var total-pipes uint u0)
(define-data-var total-leaks-detected uint u0)

;; Data Maps
(define-map water-pipes uint {
  location: (string-ascii 100),
  diameter-mm: uint,
  material: (string-ascii 20),
  installation-year: uint,
  pressure-rating: uint,
  status: (string-ascii 20),
  leak-risk-score: uint
})

(define-map pressure-readings uint {
  pipe-id: uint,
  timestamp: uint,
  pressure-psi: uint,
  flow-rate: uint,
  temperature: uint
})

(define-map leak-alerts uint {
  pipe-id: uint,
  timestamp: uint,
  alert-type: (string-ascii 30),
  severity: uint,
  pressure-drop: uint,
  resolved: bool
})

(define-map maintenance-records uint {
  pipe-id: uint,
  maintenance-date: uint,
  maintenance-type: (string-ascii 40),
  cost: uint,
  technician: (string-ascii 50)
})

;; Private Functions
(define-private (is-authorized)
  (is-eq tx-sender CONTRACT-OWNER))

(define-private (calculate-leak-risk (pressure-drop uint) (age uint) (material (string-ascii 20)))
  (let ((base-risk u0)
        (pressure-risk (if (> pressure-drop u20) (* pressure-drop u3) u0))
        (age-risk (if (> age u30) (* (- age u30) u2) u0))
        (material-risk (if (is-eq material "cast-iron") u20 u0)))
    (+ base-risk pressure-risk age-risk material-risk)))

(define-private (detect-leak (current-pressure uint) (previous-pressure uint) (threshold uint))
  (let ((pressure-drop (if (> previous-pressure current-pressure)
                         (- previous-pressure current-pressure)
                         u0)))
    (> pressure-drop threshold)))

;; Public Functions
(define-public (register-pipe (location (string-ascii 100)) (diameter uint) (material (string-ascii 20)) (installation-year uint) (pressure-rating uint))
  (let ((pipe-id (var-get next-pipe-id)))
    (asserts! (is-authorized) ERR-NOT-AUTHORIZED)
    (asserts! (> (len location) u0) ERR-INVALID-DATA)
    (asserts! (> diameter u0) ERR-INVALID-DATA)
    (asserts! (> installation-year u1900) ERR-INVALID-DATA)
    (asserts! (> pressure-rating u0) ERR-INVALID-DATA)

    (map-set water-pipes pipe-id {
      location: location,
      diameter-mm: diameter,
      material: material,
      installation-year: installation-year,
      pressure-rating: pressure-rating,
      status: "active",
      leak-risk-score: u0
    })

    (var-set next-pipe-id (+ pipe-id u1))
    (var-set total-pipes (+ (var-get total-pipes) u1))
    (ok pipe-id)))

(define-public (record-pressure-reading (pipe-id uint) (pressure uint) (flow-rate uint) (temperature uint))
  (let ((pipe (map-get? water-pipes pipe-id))
        (current-time block-height))
    (asserts! (is-some pipe) ERR-PIPE-NOT-FOUND)
    (asserts! (and (<= pressure u500) (<= flow-rate u1000) (<= temperature u100)) ERR-INVALID-DATA)

    (map-set pressure-readings current-time {
      pipe-id: pipe-id,
      timestamp: current-time,
      pressure-psi: pressure,
      flow-rate: flow-rate,
      temperature: temperature
    })

    ;; Check for potential leak
    (let ((pipe-data (unwrap-panic pipe))
          (pipe-age (- u2024 (get installation-year pipe-data)))
          (pressure-rating (get pressure-rating pipe-data))
          (material (get material pipe-data)))

      ;; Detect significant pressure drop (simplified - would use historical data in real implementation)
      (if (< pressure (* pressure-rating u7 u10)) ;; 70% of rating
          (let ((leak-risk (calculate-leak-risk (- pressure-rating pressure) pipe-age material)))
            (map-set water-pipes pipe-id (merge pipe-data {leak-risk-score: leak-risk}))

            ;; Generate leak alert
            (map-set leak-alerts current-time {
              pipe-id: pipe-id,
              timestamp: current-time,
              alert-type: "pressure-drop-detected",
              severity: (if (> leak-risk u50) u3 u2),
              pressure-drop: (- pressure-rating pressure),
              resolved: false
            })

            (var-set total-leaks-detected (+ (var-get total-leaks-detected) u1)))
          (map-set water-pipes pipe-id (merge pipe-data {leak-risk-score: u0}))))

    (ok true)))

(define-public (resolve-leak-alert (timestamp uint) (technician (string-ascii 50)))
  (let ((alert (map-get? leak-alerts timestamp)))
    (asserts! (is-authorized) ERR-NOT-AUTHORIZED)
    (asserts! (is-some alert) ERR-PIPE-NOT-FOUND)

    (let ((alert-data (unwrap-panic alert)))
      (map-set leak-alerts timestamp (merge alert-data {resolved: true}))

      ;; Record maintenance
      (map-set maintenance-records block-height {
        pipe-id: (get pipe-id alert-data),
        maintenance-date: block-height,
        maintenance-type: "leak-repair",
        cost: u5000,
        technician: technician
      })

      ;; Reset pipe status
      (let ((pipe-id (get pipe-id alert-data))
            (pipe (unwrap-panic (map-get? water-pipes pipe-id))))
        (map-set water-pipes pipe-id (merge pipe {
          status: "active",
          leak-risk-score: u0
        }))))

    (ok true)))

(define-public (schedule-preventive-maintenance (pipe-id uint) (maintenance-type (string-ascii 40)) (scheduled-date uint))
  (let ((pipe (map-get? water-pipes pipe-id)))
    (asserts! (is-authorized) ERR-NOT-AUTHORIZED)
    (asserts! (is-some pipe) ERR-PIPE-NOT-FOUND)
    (asserts! (> scheduled-date block-height) ERR-INVALID-DATA)

    (map-set maintenance-records scheduled-date {
      pipe-id: pipe-id,
      maintenance-date: scheduled-date,
      maintenance-type: maintenance-type,
      cost: u2000,
      technician: "scheduled"
    })

    (ok true)))

;; Read-only Functions
(define-read-only (get-pipe (pipe-id uint))
  (map-get? water-pipes pipe-id))

(define-read-only (get-pressure-reading (timestamp uint))
  (map-get? pressure-readings timestamp))

(define-read-only (get-leak-alert (timestamp uint))
  (map-get? leak-alerts timestamp))

(define-read-only (get-maintenance-record (timestamp uint))
  (map-get? maintenance-records timestamp))

(define-read-only (get-total-pipes)
  (var-get total-pipes))

(define-read-only (get-total-leaks-detected)
  (var-get total-leaks-detected))
