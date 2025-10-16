;; Skills Verification Engine
;; A decentralized platform for verifying candidate skills through testing and peer validation
;; Manages skill profiles, certifications, and competency assessments

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_INVALID_CANDIDATE (err u101))
(define-constant ERR_INVALID_SKILL (err u102))
(define-constant ERR_INVALID_TEST (err u103))
(define-constant ERR_ALREADY_VERIFIED (err u104))
(define-constant ERR_INSUFFICIENT_VALIDATORS (err u105))
(define-constant ERR_INVALID_SCORE (err u106))
(define-constant MINIMUM_VALIDATORS u3)
(define-constant PASSING_SCORE u70)
(define-constant MAX_SCORE u100)

;; Data Variables
(define-data-var next-candidate-id uint u1)
(define-data-var next-skill-id uint u1)
(define-data-var next-test-id uint u1)
(define-data-var platform-fee uint u50) ;; 0.5%

;; Data Maps
(define-map candidates
  { candidate-id: uint }
  {
    address: principal,
    name: (string-ascii 50),
    email: (string-ascii 100),
    profile-hash: (buff 32),
    verified: bool,
    total-skills: uint,
    reputation-score: uint,
    created-at: uint
  }
)

(define-map skills
  { skill-id: uint }
  {
    name: (string-ascii 50),
    category: (string-ascii 30),
    description: (string-ascii 200),
    difficulty-level: uint, ;; 1-5 scale
    total-tests: uint,
    active: bool,
    created-by: principal,
    created-at: uint
  }
)

(define-map candidate-skills
  { candidate-id: uint, skill-id: uint }
  {
    verified: bool,
    score: uint,
    test-count: uint,
    validators: (list 10 principal),
    validation-scores: (list 10 uint),
    last-verified: uint,
    certification-hash: (optional (buff 32))
  }
)

(define-map skill-tests
  { test-id: uint }
  {
    skill-id: uint,
    candidate-id: uint,
    test-type: (string-ascii 20), ;; "technical", "practical", "peer-review"
    score: uint,
    max-score: uint,
    validator: principal,
    test-data-hash: (buff 32),
    verified: bool,
    created-at: uint
  }
)

(define-map peer-validators
  { validator: principal }
  {
    validation-count: uint,
    accuracy-rating: uint,
    active: bool,
    specializations: (list 5 uint), ;; skill-ids
    reputation-score: uint
  }
)

;; Private Functions
(define-private (calculate-skill-score (candidate-id uint) (skill-id uint))
  (let (
    (candidate-skill (unwrap-panic (map-get? candidate-skills { candidate-id: candidate-id, skill-id: skill-id })))
    (validation-scores (get validation-scores candidate-skill))
    (validator-count (len (get validators candidate-skill)))
  )
    (if (>= validator-count MINIMUM_VALIDATORS)
      (/ (fold + validation-scores u0) validator-count)
      u0
    )
  )
)

(define-private (update-reputation (candidate-id uint) (skill-score uint))
  (let (
    (candidate (unwrap-panic (map-get? candidates { candidate-id: candidate-id })))
    (current-reputation (get reputation-score candidate))
    (total-skills (get total-skills candidate))
    (new-reputation (/ (+ (* current-reputation total-skills) skill-score) (+ total-skills u1)))
  )
    (map-set candidates
      { candidate-id: candidate-id }
      (merge candidate { reputation-score: new-reputation })
    )
  )
)

(define-private (is-valid-score (score uint))
  (and (>= score u0) (<= score MAX_SCORE))
)

;; Public Functions

;; Register a new candidate
(define-public (register-candidate (name (string-ascii 50)) (email (string-ascii 100)) (profile-hash (buff 32)))
  (let (
    (candidate-id (var-get next-candidate-id))
  )
    (map-set candidates
      { candidate-id: candidate-id }
      {
        address: tx-sender,
        name: name,
        email: email,
        profile-hash: profile-hash,
        verified: false,
        total-skills: u0,
        reputation-score: u0,
        created-at: block-height
      }
    )
    (var-set next-candidate-id (+ candidate-id u1))
    (ok candidate-id)
  )
)

;; Create a new skill category
(define-public (create-skill 
  (name (string-ascii 50)) 
  (category (string-ascii 30)) 
  (description (string-ascii 200)) 
  (difficulty-level uint)
)
  (let (
    (skill-id (var-get next-skill-id))
  )
    (asserts! (and (> difficulty-level u0) (<= difficulty-level u5)) ERR_INVALID_SKILL)
    (map-set skills
      { skill-id: skill-id }
      {
        name: name,
        category: category,
        description: description,
        difficulty-level: difficulty-level,
        total-tests: u0,
        active: true,
        created-by: tx-sender,
        created-at: block-height
      }
    )
    (var-set next-skill-id (+ skill-id u1))
    (ok skill-id)
  )
)

;; Submit a skill test
(define-public (submit-test 
  (candidate-id uint) 
  (skill-id uint) 
  (test-type (string-ascii 20)) 
  (score uint) 
  (max-score uint) 
  (test-data-hash (buff 32))
)
  (let (
    (test-id (var-get next-test-id))
    (candidate (unwrap! (map-get? candidates { candidate-id: candidate-id }) ERR_INVALID_CANDIDATE))
    (skill (unwrap! (map-get? skills { skill-id: skill-id }) ERR_INVALID_SKILL))
  )
    (asserts! (is-valid-score score) ERR_INVALID_SCORE)
    (asserts! (> max-score u0) ERR_INVALID_SCORE)
    (asserts! (<= score max-score) ERR_INVALID_SCORE)
    
    (map-set skill-tests
      { test-id: test-id }
      {
        skill-id: skill-id,
        candidate-id: candidate-id,
        test-type: test-type,
        score: score,
        max-score: max-score,
        validator: tx-sender,
        test-data-hash: test-data-hash,
        verified: false,
        created-at: block-height
      }
    )
    
    ;; Update skill test count
    (map-set skills
      { skill-id: skill-id }
      (merge skill { total-tests: (+ (get total-tests skill) u1) })
    )
    
    (var-set next-test-id (+ test-id u1))
    (ok test-id)
  )
)

;; Validate a skill test (peer validation)
(define-public (validate-skill-test (candidate-id uint) (skill-id uint) (validation-score uint))
  (let (
    (candidate (unwrap! (map-get? candidates { candidate-id: candidate-id }) ERR_INVALID_CANDIDATE))
    (skill (unwrap! (map-get? skills { skill-id: skill-id }) ERR_INVALID_SKILL))
    (existing-skill (default-to 
      {
        verified: false,
        score: u0,
        test-count: u0,
        validators: (list),
        validation-scores: (list),
        last-verified: u0,
        certification-hash: none
      }
      (map-get? candidate-skills { candidate-id: candidate-id, skill-id: skill-id })
    ))
    (current-validators (get validators existing-skill))
    (current-scores (get validation-scores existing-skill))
  )
    (asserts! (is-valid-score validation-score) ERR_INVALID_SCORE)
    (asserts! (< (len current-validators) u10) ERR_INVALID_TEST) ;; Max 10 validators
    
    ;; Add validator and score
    (let (
      (new-validators (unwrap! (as-max-len? (append current-validators tx-sender) u10) ERR_INVALID_TEST))
      (new-scores (unwrap! (as-max-len? (append current-scores validation-score) u10) ERR_INVALID_TEST))
      (validator-count (len new-validators))
    )
      (map-set candidate-skills
        { candidate-id: candidate-id, skill-id: skill-id }
        (merge existing-skill {
          validators: new-validators,
          validation-scores: new-scores,
          test-count: (+ (get test-count existing-skill) u1),
          last-verified: block-height
        })
      )
      
      ;; Check if we have enough validators to verify
      (if (>= validator-count MINIMUM_VALIDATORS)
        (let (
          (final-score (calculate-skill-score candidate-id skill-id))
          (is-verified (>= final-score PASSING_SCORE))
        )
          (map-set candidate-skills
            { candidate-id: candidate-id, skill-id: skill-id }
            (merge (unwrap-panic (map-get? candidate-skills { candidate-id: candidate-id, skill-id: skill-id }))
              {
                verified: is-verified,
                score: final-score
              }
            )
          )
          
          ;; Update candidate reputation if verified
          (if is-verified
            (begin
              (update-reputation candidate-id final-score)
              (map-set candidates
                { candidate-id: candidate-id }
                (merge candidate { 
                  total-skills: (+ (get total-skills candidate) u1),
                  verified: true 
                })
              )
            )
            true
          )
          
          (ok { verified: is-verified, score: final-score })
        )
        (ok { verified: false, score: u0 })
      )
    )
  )
)

;; Register as peer validator
(define-public (register-validator (specializations (list 5 uint)))
  (begin
    (map-set peer-validators
      { validator: tx-sender }
      {
        validation-count: u0,
        accuracy-rating: u100,
        active: true,
        specializations: specializations,
        reputation-score: u100
      }
    )
    (ok true)
  )
)

;; Issue certification for verified skill
(define-public (issue-certification (candidate-id uint) (skill-id uint) (certification-hash (buff 32)))
  (let (
    (candidate-skill (unwrap! (map-get? candidate-skills { candidate-id: candidate-id, skill-id: skill-id }) ERR_INVALID_SKILL))
  )
    (asserts! (get verified candidate-skill) ERR_INVALID_TEST)
    (asserts! (>= (get score candidate-skill) PASSING_SCORE) ERR_INVALID_SCORE)
    
    (map-set candidate-skills
      { candidate-id: candidate-id, skill-id: skill-id }
      (merge candidate-skill { certification-hash: (some certification-hash) })
    )
    (ok true)
  )
)

;; Read-only functions

(define-read-only (get-candidate (candidate-id uint))
  (map-get? candidates { candidate-id: candidate-id })
)

(define-read-only (get-skill (skill-id uint))
  (map-get? skills { skill-id: skill-id })
)

(define-read-only (get-candidate-skill (candidate-id uint) (skill-id uint))
  (map-get? candidate-skills { candidate-id: candidate-id, skill-id: skill-id })
)

(define-read-only (get-test (test-id uint))
  (map-get? skill-tests { test-id: test-id })
)

(define-read-only (get-validator (validator principal))
  (map-get? peer-validators { validator: validator })
)

(define-read-only (get-platform-fee)
  (var-get platform-fee)
)
