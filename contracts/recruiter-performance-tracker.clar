;; Recruiter Performance Tracker
;; Track recruiter performance and calculate compensation based on successful placements
;; Monitor placement retention, candidate quality, and optimize recruitment outcomes

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_INVALID_RECRUITER (err u201))
(define-constant ERR_INVALID_PLACEMENT (err u202))
(define-constant ERR_INVALID_CANDIDATE (err u203))
(define-constant ERR_INSUFFICIENT_FUNDS (err u204))
(define-constant ERR_PLACEMENT_EXISTS (err u205))
(define-constant ERR_INVALID_PERIOD (err u206))
(define-constant ERR_INVALID_RATING (err u207))
(define-constant MIN_RATING u1)
(define-constant MAX_RATING u5)
(define-constant RETENTION_THRESHOLD_DAYS u90) ;; 3 months
(define-constant BASE_COMMISSION_RATE u1000) ;; 10%
(define-constant PERFORMANCE_BONUS_RATE u250) ;; 2.5% additional
(define-constant MIN_PERFORMANCE_SCORE u80)

;; Data Variables
(define-data-var next-recruiter-id uint u1)
(define-data-var next-placement-id uint u1)
(define-data-var next-review-id uint u1)
(define-data-var platform-treasury uint u0)
(define-data-var total-commission-paid uint u0)

;; Data Maps
(define-map recruiters
  { recruiter-id: uint }
  {
    address: principal,
    name: (string-ascii 50),
    email: (string-ascii 100),
    specializations: (list 5 (string-ascii 30)),
    active: bool,
    total-placements: uint,
    successful-placements: uint,
    total-commission-earned: uint,
    avg-placement-quality: uint,
    retention-rate: uint,
    performance-score: uint,
    tier-level: uint, ;; 1-5 tiers
    joined-at: uint,
    last-active: uint
  }
)

(define-map placements
  { placement-id: uint }
  {
    recruiter-id: uint,
    candidate-address: principal,
    employer-address: principal,
    job-title: (string-ascii 100),
    job-category: (string-ascii 30),
    salary-amount: uint,
    commission-rate: uint,
    commission-amount: uint,
    placement-date: uint,
    retention-period: uint,
    status: (string-ascii 20), ;; "active", "terminated", "completed"
    quality-score: uint,
    verified: bool,
    commission-paid: bool
  }
)

(define-map placement-reviews
  { review-id: uint }
  {
    placement-id: uint,
    reviewer: principal, ;; employer or candidate
    reviewer-type: (string-ascii 10), ;; "employer", "candidate"
    quality-rating: uint, ;; 1-5 scale
    cultural-fit: uint, ;; 1-5 scale
    technical-skill: uint, ;; 1-5 scale
    communication: uint, ;; 1-5 scale
    overall-satisfaction: uint, ;; 1-5 scale
    comments: (string-ascii 500),
    review-date: uint
  }
)

(define-map recruiter-metrics
  { recruiter-id: uint, period: uint } ;; period as month-year (YYYYMM)
  {
    placements-made: uint,
    successful-placements: uint,
    avg-time-to-fill: uint, ;; in days
    candidate-satisfaction: uint,
    employer-satisfaction: uint,
    retention-rate: uint,
    commission-earned: uint,
    performance-score: uint
  }
)

(define-map employer-feedback
  { employer: principal, placement-id: uint }
  {
    recruiter-id: uint,
    hire-satisfaction: uint, ;; 1-5 scale
    candidate-quality: uint, ;; 1-5 scale
    process-efficiency: uint, ;; 1-5 scale
    time-to-hire: uint, ;; days
    would-recommend: bool,
    feedback-text: (string-ascii 300)
  }
)

(define-map candidate-feedback
  { candidate: principal, placement-id: uint }
  {
    recruiter-id: uint,
    process-satisfaction: uint, ;; 1-5 scale
    communication-quality: uint, ;; 1-5 scale
    job-match-accuracy: uint, ;; 1-5 scale
    support-level: uint, ;; 1-5 scale
    would-recommend: bool,
    feedback-text: (string-ascii 300)
  }
)

;; Private Functions
(define-private (calculate-commission (salary uint) (commission-rate uint))
  (/ (* salary commission-rate) u10000)
)

(define-private (calculate-performance-score (recruiter-id uint))
  (let (
    (recruiter (unwrap-panic (map-get? recruiters { recruiter-id: recruiter-id })))
    (total-placements (get total-placements recruiter))
    (successful-placements (get successful-placements recruiter))
    (retention-rate (get retention-rate recruiter))
    (quality-score (get avg-placement-quality recruiter))
  )
    (if (> total-placements u0)
      (let (
        (success-rate (/ (* successful-placements u100) total-placements))
        (weighted-score (+ (* success-rate u40) (* retention-rate u30) (* quality-score u30)))
      )
        (/ weighted-score u100)
      )
      u0
    )
  )
)

(define-private (update-recruiter-tier (recruiter-id uint) (performance-score uint))
  (if (>= performance-score u90)
    u5 ;; Elite
    (if (>= performance-score u80)
      u4 ;; Expert
      (if (>= performance-score u70)
        u3 ;; Advanced
        (if (>= performance-score u60)
          u2 ;; Intermediate
          u1 ;; Beginner
        )
      )
    )
  )
)

(define-private (calculate-bonus-rate (performance-score uint) (tier-level uint))
  (let (
    (performance-bonus (if (>= performance-score MIN_PERFORMANCE_SCORE) PERFORMANCE_BONUS_RATE u0))
    (tier-bonus (* tier-level u50)) ;; 0.5% per tier level
  )
    (+ BASE_COMMISSION_RATE performance-bonus tier-bonus)
  )
)

(define-private (is-valid-rating (rating uint))
  (and (>= rating MIN_RATING) (<= rating MAX_RATING))
)

;; Public Functions

;; Register as a recruiter
(define-public (register-recruiter 
  (name (string-ascii 50)) 
  (email (string-ascii 100)) 
  (specializations (list 5 (string-ascii 30)))
)
  (let (
    (recruiter-id (var-get next-recruiter-id))
  )
    (map-set recruiters
      { recruiter-id: recruiter-id }
      {
        address: tx-sender,
        name: name,
        email: email,
        specializations: specializations,
        active: true,
        total-placements: u0,
        successful-placements: u0,
        total-commission-earned: u0,
        avg-placement-quality: u0,
        retention-rate: u0,
        performance-score: u100, ;; Starting score
        tier-level: u1,
        joined-at: block-height,
        last-active: block-height
      }
    )
    (var-set next-recruiter-id (+ recruiter-id u1))
    (ok recruiter-id)
  )
)

;; Record a successful placement
(define-public (record-placement 
  (recruiter-id uint)
  (candidate-address principal)
  (employer-address principal)
  (job-title (string-ascii 100))
  (job-category (string-ascii 30))
  (salary-amount uint)
  (commission-rate uint)
)
  (let (
    (placement-id (var-get next-placement-id))
    (recruiter (unwrap! (map-get? recruiters { recruiter-id: recruiter-id }) ERR_INVALID_RECRUITER))
    (commission-amount (calculate-commission salary-amount commission-rate))
  )
    (asserts! (is-eq tx-sender (get address recruiter)) ERR_UNAUTHORIZED)
    
    (map-set placements
      { placement-id: placement-id }
      {
        recruiter-id: recruiter-id,
        candidate-address: candidate-address,
        employer-address: employer-address,
        job-title: job-title,
        job-category: job-category,
        salary-amount: salary-amount,
        commission-rate: commission-rate,
        commission-amount: commission-amount,
        placement-date: block-height,
        retention-period: u0,
        status: "active",
        quality-score: u0,
        verified: false,
        commission-paid: false
      }
    )
    
    ;; Update recruiter statistics
    (map-set recruiters
      { recruiter-id: recruiter-id }
      (merge recruiter {
        total-placements: (+ (get total-placements recruiter) u1),
        last-active: block-height
      })
    )
    
    (var-set next-placement-id (+ placement-id u1))
    (ok placement-id)
  )
)

;; Submit placement review
(define-public (submit-placement-review
  (placement-id uint)
  (reviewer-type (string-ascii 10))
  (quality-rating uint)
  (cultural-fit uint)
  (technical-skill uint)
  (communication uint)
  (overall-satisfaction uint)
  (comments (string-ascii 500))
)
  (let (
    (review-id (var-get next-review-id))
    (placement (unwrap! (map-get? placements { placement-id: placement-id }) ERR_INVALID_PLACEMENT))
  )
    ;; Validate ratings
    (asserts! (is-valid-rating quality-rating) ERR_INVALID_RATING)
    (asserts! (is-valid-rating cultural-fit) ERR_INVALID_RATING)
    (asserts! (is-valid-rating technical-skill) ERR_INVALID_RATING)
    (asserts! (is-valid-rating communication) ERR_INVALID_RATING)
    (asserts! (is-valid-rating overall-satisfaction) ERR_INVALID_RATING)
    
    ;; Verify reviewer is authorized
    (asserts! (or 
      (is-eq tx-sender (get candidate-address placement))
      (is-eq tx-sender (get employer-address placement))
    ) ERR_UNAUTHORIZED)
    
    (map-set placement-reviews
      { review-id: review-id }
      {
        placement-id: placement-id,
        reviewer: tx-sender,
        reviewer-type: reviewer-type,
        quality-rating: quality-rating,
        cultural-fit: cultural-fit,
        technical-skill: technical-skill,
        communication: communication,
        overall-satisfaction: overall-satisfaction,
        comments: comments,
        review-date: block-height
      }
    )
    
    (var-set next-review-id (+ review-id u1))
    (ok review-id)
  )
)

;; Verify placement success and pay commission
(define-public (verify-placement-success (placement-id uint))
  (let (
    (placement (unwrap! (map-get? placements { placement-id: placement-id }) ERR_INVALID_PLACEMENT))
    (recruiter-id (get recruiter-id placement))
    (recruiter (unwrap! (map-get? recruiters { recruiter-id: recruiter-id }) ERR_INVALID_RECRUITER))
    (days-active (- block-height (get placement-date placement)))
  )
    (asserts! (>= days-active RETENTION_THRESHOLD_DAYS) ERR_INVALID_PERIOD)
    (asserts! (not (get commission-paid placement)) ERR_PLACEMENT_EXISTS)
    
    ;; Calculate final performance score and commission
    (let (
      (performance-score (calculate-performance-score recruiter-id))
      (tier-level (update-recruiter-tier recruiter-id performance-score))
      (final-commission-rate (calculate-bonus-rate performance-score tier-level))
      (final-commission (calculate-commission (get salary-amount placement) final-commission-rate))
    )
      ;; Update placement status
      (map-set placements
        { placement-id: placement-id }
        (merge placement {
          retention-period: days-active,
          status: "completed",
          verified: true,
          commission-paid: true,
          commission-amount: final-commission
        })
      )
      
      ;; Update recruiter metrics
      (map-set recruiters
        { recruiter-id: recruiter-id }
        (merge recruiter {
          successful-placements: (+ (get successful-placements recruiter) u1),
          total-commission-earned: (+ (get total-commission-earned recruiter) final-commission),
          performance-score: performance-score,
          tier-level: tier-level
        })
      )
      
      (var-set total-commission-paid (+ (var-get total-commission-paid) final-commission))
      (ok final-commission)
    )
  )
)

;; Submit employer feedback
(define-public (submit-employer-feedback
  (placement-id uint)
  (hire-satisfaction uint)
  (candidate-quality uint)
  (process-efficiency uint)
  (time-to-hire uint)
  (would-recommend bool)
  (feedback-text (string-ascii 300))
)
  (let (
    (placement (unwrap! (map-get? placements { placement-id: placement-id }) ERR_INVALID_PLACEMENT))
  )
    (asserts! (is-eq tx-sender (get employer-address placement)) ERR_UNAUTHORIZED)
    (asserts! (is-valid-rating hire-satisfaction) ERR_INVALID_RATING)
    (asserts! (is-valid-rating candidate-quality) ERR_INVALID_RATING)
    (asserts! (is-valid-rating process-efficiency) ERR_INVALID_RATING)
    
    (map-set employer-feedback
      { employer: tx-sender, placement-id: placement-id }
      {
        recruiter-id: (get recruiter-id placement),
        hire-satisfaction: hire-satisfaction,
        candidate-quality: candidate-quality,
        process-efficiency: process-efficiency,
        time-to-hire: time-to-hire,
        would-recommend: would-recommend,
        feedback-text: feedback-text
      }
    )
    (ok true)
  )
)

;; Submit candidate feedback
(define-public (submit-candidate-feedback
  (placement-id uint)
  (process-satisfaction uint)
  (communication-quality uint)
  (job-match-accuracy uint)
  (support-level uint)
  (would-recommend bool)
  (feedback-text (string-ascii 300))
)
  (let (
    (placement (unwrap! (map-get? placements { placement-id: placement-id }) ERR_INVALID_PLACEMENT))
  )
    (asserts! (is-eq tx-sender (get candidate-address placement)) ERR_UNAUTHORIZED)
    (asserts! (is-valid-rating process-satisfaction) ERR_INVALID_RATING)
    (asserts! (is-valid-rating communication-quality) ERR_INVALID_RATING)
    (asserts! (is-valid-rating job-match-accuracy) ERR_INVALID_RATING)
    (asserts! (is-valid-rating support-level) ERR_INVALID_RATING)
    
    (map-set candidate-feedback
      { candidate: tx-sender, placement-id: placement-id }
      {
        recruiter-id: (get recruiter-id placement),
        process-satisfaction: process-satisfaction,
        communication-quality: communication-quality,
        job-match-accuracy: job-match-accuracy,
        support-level: support-level,
        would-recommend: would-recommend,
        feedback-text: feedback-text
      }
    )
    (ok true)
  )
)

;; Read-only Functions

(define-read-only (get-recruiter (recruiter-id uint))
  (map-get? recruiters { recruiter-id: recruiter-id })
)

(define-read-only (get-placement (placement-id uint))
  (map-get? placements { placement-id: placement-id })
)

(define-read-only (get-placement-review (review-id uint))
  (map-get? placement-reviews { review-id: review-id })
)

(define-read-only (get-recruiter-metrics (recruiter-id uint) (period uint))
  (map-get? recruiter-metrics { recruiter-id: recruiter-id, period: period })
)

(define-read-only (get-employer-feedback (employer principal) (placement-id uint))
  (map-get? employer-feedback { employer: employer, placement-id: placement-id })
)

(define-read-only (get-candidate-feedback (candidate principal) (placement-id uint))
  (map-get? candidate-feedback { candidate: candidate, placement-id: placement-id })
)

(define-read-only (get-platform-stats)
  {
    total-commission-paid: (var-get total-commission-paid),
    platform-treasury: (var-get platform-treasury),
    total-recruiters: (- (var-get next-recruiter-id) u1),
    total-placements: (- (var-get next-placement-id) u1)
  }
)
