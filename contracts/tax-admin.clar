;; Dynamic Tax Collection Protocol - Administrative Contract
;; This contract handles governance, reporting, and advanced administrative functions
;; for the tax collection system.

;; Error codes
(define-constant ERR-UNAUTHORIZED (err u201))
(define-constant ERR-INVALID-PARAMETERS (err u202))
(define-constant ERR-INSUFFICIENT-PERMISSIONS (err u203))
(define-constant ERR-INVALID-ADMIN (err u204))
(define-constant ERR-ADMIN-ALREADY-EXISTS (err u205))
(define-constant ERR-ADMIN-NOT-FOUND (err u206))
(define-constant ERR-INVALID-PERIOD (err u207))
(define-constant ERR-REPORT-NOT-FOUND (err u208))
(define-constant ERR-ANALYSIS-ERROR (err u209))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MAX-ADMINS u10)
(define-constant REPORTING-PERIOD u144) ;; Approximately 1 day in blocks
(define-constant MIN-COMPLIANCE-RATE u8000) ;; 80% minimum compliance rate
(define-constant ANALYSIS-WINDOW u1008) ;; 1 week in blocks

;; Administrative roles
(define-constant ROLE-SUPER-ADMIN u1)
(define-constant ROLE-TAX-ADMIN u2)
(define-constant ROLE-REPORTING-ADMIN u3)
(define-constant ROLE-COMPLIANCE-OFFICER u4)

;; Data variables for system administration
(define-data-var total-admins uint u1) ;; Contract owner is first admin
(define-data-var current-reporting-period uint u0)
(define-data-var last-system-analysis uint u0)
(define-data-var system-health-status uint u100) ;; 100 = healthy
(define-data-var compliance-threshold uint MIN-COMPLIANCE-RATE)
(define-data-var emergency-mode bool false)

;; Admin management maps
(define-map admin-roles principal uint)
(define-map admin-permissions principal (list 10 uint))
(define-map admin-activity principal {last-action: uint, actions-count: uint})

;; Reporting and analytics maps
(define-map period-reports 
  uint 
  {
    start-block: uint,
    end-block: uint,
    total-collections: uint,
    total-taxpayers: uint,
    average-rate: uint,
    compliance-rate: uint,
    anomalies-detected: uint
  }
)

;; Tax policy configuration map
(define-map policy-settings
  (string-ascii 32)
  {
    setting-value: uint,
    last-updated: uint,
    updated-by: principal
  }
)

;; Compliance monitoring maps
(define-map taxpayer-compliance
  principal
  {
    compliance-score: uint,
    last-assessment: uint,
    violations-count: uint,
    risk-level: uint
  }
)

;; System alerts and notifications
(define-map system-alerts
  uint
  {
    alert-type: uint,
    severity: uint,
    message: (string-ascii 256),
    triggered-by: principal,
    timestamp: uint,
    resolved: bool
  }
)

;; Initialize contract owner as super admin
(map-set admin-roles CONTRACT-OWNER ROLE-SUPER-ADMIN)
(map-set admin-permissions CONTRACT-OWNER (list ROLE-SUPER-ADMIN ROLE-TAX-ADMIN ROLE-REPORTING-ADMIN ROLE-COMPLIANCE-OFFICER))

;; Private helper functions

;; Check if user has specific admin role
(define-private (has-admin-role (user principal) (required-role uint))
  (let (
    (user-permissions (default-to (list) (map-get? admin-permissions user)))
  )
    (is-some (index-of user-permissions required-role))
  )
)

;; Calculate system health based on various metrics
(define-private (calculate-system-health)
  (let (
    (current-period (var-get current-reporting-period))
    (latest-report (map-get? period-reports current-period))
  )
    (match latest-report
      report-data 
        (let (
          (compliance (get compliance-rate report-data))
          (anomalies (get anomalies-detected report-data))
          (base-health u100)
        )
          (if (< compliance (var-get compliance-threshold))
            (- base-health u20)
            (if (> anomalies u5)
              (- base-health u10)
              base-health
            )
          )
        )
      u50 ;; Default to poor health if no reports available
    )
  )
)

;; Generate compliance score for a taxpayer
(define-private (calculate-compliance-score (taxpayer principal) (transactions uint) (violations uint))
  (let (
    (base-score u100)
    (penalty-per-violation u10)
    (bonus-for-activity (if (> transactions u10) u5 u0))
  )
    (+ 
      (- base-score (* violations penalty-per-violation))
      bonus-for-activity
    )
  )
)

;; Update admin activity tracking
(define-private (update-admin-activity (admin principal))
  (let (
    (current-activity (default-to {last-action: u0, actions-count: u0} (map-get? admin-activity admin)))
  )
    (map-set admin-activity admin 
      {
        last-action: stacks-block-height,
        actions-count: (+ (get actions-count current-activity) u1)
      }
    )
  )
)

;; Public administrative functions

;; Add new admin with specific role
(define-public (add-admin (new-admin principal) (role uint) (permissions (list 10 uint)))
  (begin
    (asserts! (has-admin-role tx-sender ROLE-SUPER-ADMIN) ERR-UNAUTHORIZED)
    (asserts! (< (var-get total-admins) MAX-ADMINS) ERR-INVALID-PARAMETERS)
    (asserts! (is-none (map-get? admin-roles new-admin)) ERR-ADMIN-ALREADY-EXISTS)
    (asserts! (and (>= role ROLE-SUPER-ADMIN) (<= role ROLE-COMPLIANCE-OFFICER)) ERR-INVALID-PARAMETERS)
    
    (map-set admin-roles new-admin role)
    (map-set admin-permissions new-admin permissions)
    (var-set total-admins (+ (var-get total-admins) u1))
    (update-admin-activity tx-sender)
    
    (ok true)
  )
)

;; Remove admin (super admin only)
(define-public (remove-admin (admin principal))
  (begin
    (asserts! (has-admin-role tx-sender ROLE-SUPER-ADMIN) ERR-UNAUTHORIZED)
    (asserts! (is-some (map-get? admin-roles admin)) ERR-ADMIN-NOT-FOUND)
    (asserts! (not (is-eq admin CONTRACT-OWNER)) ERR-UNAUTHORIZED) ;; Cannot remove contract owner
    
    (map-delete admin-roles admin)
    (map-delete admin-permissions admin)
    (var-set total-admins (- (var-get total-admins) u1))
    (update-admin-activity tx-sender)
    
    (ok true)
  )
)

;; Update policy settings
(define-public (update-policy-setting (setting-name (string-ascii 32)) (value uint))
  (begin
    (asserts! (has-admin-role tx-sender ROLE-TAX-ADMIN) ERR-UNAUTHORIZED)
    
    (map-set policy-settings setting-name 
      {
        setting-value: value,
        last-updated: stacks-block-height,
        updated-by: tx-sender
      }
    )
    (update-admin-activity tx-sender)
    
    (ok true)
  )
)

;; Generate periodic tax collection report
(define-public (generate-period-report 
  (period-id uint) 
  (start-block uint) 
  (end-block uint) 
  (collections uint) 
  (taxpayers uint) 
  (avg-rate uint)
  (compliance uint)
  (anomalies uint)
)
  (begin
    (asserts! (has-admin-role tx-sender ROLE-REPORTING-ADMIN) ERR-UNAUTHORIZED)
    (asserts! (< start-block end-block) ERR-INVALID-PERIOD)
    
    (map-set period-reports period-id 
      {
        start-block: start-block,
        end-block: end-block,
        total-collections: collections,
        total-taxpayers: taxpayers,
        average-rate: avg-rate,
        compliance-rate: compliance,
        anomalies-detected: anomalies
      }
    )
    
    (var-set current-reporting-period period-id)
    (update-admin-activity tx-sender)
    
    (ok true)
  )
)

;; Assess taxpayer compliance
(define-public (assess-taxpayer-compliance (taxpayer principal) (transactions uint) (violations uint))
  (let (
    (compliance-score (calculate-compliance-score taxpayer transactions violations))
    (risk-level (if (< compliance-score u50) u3 (if (< compliance-score u70) u2 u1)))
  )
    (asserts! (has-admin-role tx-sender ROLE-COMPLIANCE-OFFICER) ERR-UNAUTHORIZED)
    
    (map-set taxpayer-compliance taxpayer 
      {
        compliance-score: compliance-score,
        last-assessment: stacks-block-height,
        violations-count: violations,
        risk-level: risk-level
      }
    )
    (update-admin-activity tx-sender)
    
    (ok compliance-score)
  )
)

;; Create system alert
(define-public (create-alert (alert-type uint) (severity uint) (message (string-ascii 256)))
  (let (
    (alert-id (var-get current-reporting-period)) ;; Use period as alert ID base
  )
    (asserts! (has-admin-role tx-sender ROLE-REPORTING-ADMIN) ERR-UNAUTHORIZED)
    
    (map-set system-alerts alert-id 
      {
        alert-type: alert-type,
        severity: severity,
        message: message,
        triggered-by: tx-sender,
        timestamp: stacks-block-height,
        resolved: false
      }
    )
    (update-admin-activity tx-sender)
    
    (ok alert-id)
  )
)

;; Resolve system alert
(define-public (resolve-alert (alert-id uint))
  (let (
    (alert-data (unwrap! (map-get? system-alerts alert-id) ERR-REPORT-NOT-FOUND))
  )
    (asserts! (has-admin-role tx-sender ROLE-REPORTING-ADMIN) ERR-UNAUTHORIZED)
    
    (map-set system-alerts alert-id 
      (merge alert-data { resolved: true })
    )
    (update-admin-activity tx-sender)
    
    (ok true)
  )
)

;; Perform system health analysis
(define-public (perform-system-analysis)
  (let (
    (health-score (calculate-system-health))
  )
    (asserts! (has-admin-role tx-sender ROLE-REPORTING-ADMIN) ERR-UNAUTHORIZED)
    
    (var-set system-health-status health-score)
    (var-set last-system-analysis stacks-block-height)
    (update-admin-activity tx-sender)
    
    ;; Create alert if health is poor
    (if (< health-score u60)
      (map-set system-alerts stacks-block-height
        {
          alert-type: u1, ;; Health alert
          severity: u3, ;; High severity
          message: "System health degraded - immediate attention required",
          triggered-by: tx-sender,
          timestamp: stacks-block-height,
          resolved: false
        }
      )
      true
    )
    
    (ok health-score)
  )
)

;; Toggle emergency mode
(define-public (toggle-emergency-mode)
  (begin
    (asserts! (has-admin-role tx-sender ROLE-SUPER-ADMIN) ERR-UNAUTHORIZED)
    (var-set emergency-mode (not (var-get emergency-mode)))
    (update-admin-activity tx-sender)
    
    (ok (var-get emergency-mode))
  )
)

;; Bulk compliance assessment
(define-public (bulk-assess-compliance (taxpayers (list 50 {taxpayer: principal, transactions: uint, violations: uint})))
  (let (
    (results (map assess-single-taxpayer taxpayers))
  )
    (asserts! (has-admin-role tx-sender ROLE-COMPLIANCE-OFFICER) ERR-UNAUTHORIZED)
    (ok results)
  )
)

;; Helper for bulk assessment
(define-private (assess-single-taxpayer (data {taxpayer: principal, transactions: uint, violations: uint}))
  (let (
    (taxpayer (get taxpayer data))
    (transactions (get transactions data))
    (violations (get violations data))
    (compliance-score (calculate-compliance-score taxpayer transactions violations))
  )
    { taxpayer: taxpayer, compliance-score: compliance-score }
  )
)

;; Read-only functions for data retrieval

;; Get admin information
(define-read-only (get-admin-info (admin principal))
  {
    role: (map-get? admin-roles admin),
    permissions: (map-get? admin-permissions admin),
    activity: (map-get? admin-activity admin)
  }
)

;; Get period report
(define-read-only (get-period-report (period-id uint))
  (map-get? period-reports period-id)
)

;; Get policy setting
(define-read-only (get-policy-setting (setting-name (string-ascii 32)))
  (map-get? policy-settings setting-name)
)

;; Get taxpayer compliance
(define-read-only (get-taxpayer-compliance (taxpayer principal))
  (map-get? taxpayer-compliance taxpayer)
)

;; Get system alert
(define-read-only (get-system-alert (alert-id uint))
  (map-get? system-alerts alert-id)
)

;; Get system overview
(define-read-only (get-system-overview)
  {
    total-admins: (var-get total-admins),
    current-period: (var-get current-reporting-period),
    last-analysis: (var-get last-system-analysis),
    health-status: (var-get system-health-status),
    compliance-threshold: (var-get compliance-threshold),
    emergency-mode: (var-get emergency-mode)
  }
)

;; Get admin activity summary
(define-read-only (get-admin-activity-summary)
  (let (
    (owner-activity (default-to {last-action: u0, actions-count: u0} (map-get? admin-activity CONTRACT-OWNER)))
  )
    {
      total-admins: (var-get total-admins),
      owner-activity: owner-activity
    }
  )
)

;; Check if user is admin
(define-read-only (is-admin (user principal))
  (is-some (map-get? admin-roles user))
)

;; Get compliance statistics
(define-read-only (get-compliance-stats)
  {
    compliance-threshold: (var-get compliance-threshold),
    last-analysis: (var-get last-system-analysis),
    system-health: (var-get system-health-status)
  }
)

