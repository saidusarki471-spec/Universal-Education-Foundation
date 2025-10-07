;; AI Personalized Tutoring Contract
;; Free, adaptive learning platform that adjusts to individual student needs
;; Manages personalized learning paths, progress tracking, and adaptive difficulty adjustment

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-difficulty (err u104))
(define-constant err-invalid-progress (err u105))
(define-constant err-module-not-active (err u106))

;; Data Maps and Variables
(define-map students
    { student-id: principal }
    {
        name: (string-ascii 100),
        registration-date: uint,
        total-modules-completed: uint,
        current-level: uint,
        learning-preference: (string-ascii 50),
        active: bool
    }
)

(define-map learning-modules
    { module-id: uint }
    {
        title: (string-ascii 200),
        description: (string-ascii 500),
        difficulty-level: uint,
        estimated-duration: uint,
        prerequisites: (list 10 uint),
        content-hash: (buff 32),
        creator: principal,
        active: bool,
        completion-count: uint
    }
)

(define-map student-progress
    { student-id: principal, module-id: uint }
    {
        start-date: uint,
        completion-date: (optional uint),
        current-progress: uint,
        quiz-scores: (list 20 uint),
        time-spent: uint,
        difficulty-adjustments: uint,
        status: (string-ascii 20)
    }
)

(define-map adaptive-settings
    { student-id: principal }
    {
        preferred-pace: uint,
        difficulty-preference: uint,
        learning-style: (string-ascii 50),
        success-rate: uint,
        last-activity: uint,
        performance-trend: int
    }
)

(define-map learning-achievements
    { student-id: principal, achievement-id: uint }
    {
        achievement-type: (string-ascii 50),
        description: (string-ascii 200),
        earned-date: uint,
        points-awarded: uint,
        badge-level: uint
    }
)

(define-map tutoring-sessions
    { session-id: uint }
    {
        student-id: principal,
        module-id: uint,
        start-time: uint,
        end-time: (optional uint),
        interaction-count: uint,
        hints-used: uint,
        session-score: uint,
        adaptive-changes: (list 5 (string-ascii 50))
    }
)

;; Data Variables
(define-data-var next-module-id uint u1)
(define-data-var next-achievement-id uint u1)
(define-data-var next-session-id uint u1)
(define-data-var total-students uint u0)
(define-data-var platform-active bool true)

;; Private Functions

(define-private (is-owner (sender principal))
    (is-eq sender contract-owner)
)

(define-private (is-student-registered (student-id principal))
    (is-some (map-get? students { student-id: student-id }))
)

(define-private (is-module-active (module-id uint))
    (match (map-get? learning-modules { module-id: module-id })
        module-data (get active module-data)
        false
    )
)

(define-private (calculate-adaptive-difficulty (student-id principal) (base-difficulty uint))
    (let (
        (settings (default-to 
            { preferred-pace: u50, difficulty-preference: u50, learning-style: "balanced", 
              success-rate: u50, last-activity: u0, performance-trend: 0 }
            (map-get? adaptive-settings { student-id: student-id })
        ))
        (success-rate (get success-rate settings))
        (trend (get performance-trend settings))
    )
        (if (> success-rate u80)
            (+ base-difficulty u1)
            (if (< success-rate u40)
                (if (> base-difficulty u1) (- base-difficulty u1) u1)
                base-difficulty
            )
        )
    )
)

(define-private (update-performance-metrics (student-id principal) (score uint))
    (let (
        (current-settings (default-to 
            { preferred-pace: u50, difficulty-preference: u50, learning-style: "balanced", 
              success-rate: u50, last-activity: stacks-block-height, performance-trend: 0 }
            (map-get? adaptive-settings { student-id: student-id })
        ))
        (current-rate (get success-rate current-settings))
        (new-rate (/ (+ (* current-rate u9) score) u10))
        (trend-change (if (> score current-rate) 1 -1))
    )
        (map-set adaptive-settings
            { student-id: student-id }
            (merge current-settings {
                success-rate: new-rate,
                last-activity: stacks-block-height,
                performance-trend: trend-change
            })
        )
    )
)

;; Public Functions

;; Initialize the contract
(define-public (initialize)
    (begin
        (asserts! (is-owner tx-sender) err-owner-only)
        (var-set platform-active true)
        (ok "AI Personalized Tutoring Platform initialized successfully")
    )
)

;; Register a new student
(define-public (register-student (name (string-ascii 100)) (learning-preference (string-ascii 50)))
    (let (
        (student-id tx-sender)
    )
        (asserts! (var-get platform-active) err-module-not-active)
        (asserts! (not (is-student-registered student-id)) err-already-exists)
        (map-set students
            { student-id: student-id }
            {
                name: name,
                registration-date: stacks-block-height,
                total-modules-completed: u0,
                current-level: u1,
                learning-preference: learning-preference,
                active: true
            }
        )
        (map-set adaptive-settings
            { student-id: student-id }
            {
                preferred-pace: u50,
                difficulty-preference: u50,
                learning-style: learning-preference,
                success-rate: u50,
                last-activity: stacks-block-height,
                performance-trend: 0
            }
        )
        (var-set total-students (+ (var-get total-students) u1))
        (ok "Student registered successfully")
    )
)

;; Create a new learning module
(define-public (create-learning-module 
    (title (string-ascii 200))
    (description (string-ascii 500))
    (difficulty-level uint)
    (estimated-duration uint)
    (prerequisites (list 10 uint))
    (content-hash (buff 32))
)
    (let (
        (module-id (var-get next-module-id))
    )
        (asserts! (var-get platform-active) err-module-not-active)
        (asserts! (and (>= difficulty-level u1) (<= difficulty-level u10)) err-invalid-difficulty)
        (map-set learning-modules
            { module-id: module-id }
            {
                title: title,
                description: description,
                difficulty-level: difficulty-level,
                estimated-duration: estimated-duration,
                prerequisites: prerequisites,
                content-hash: content-hash,
                creator: tx-sender,
                active: true,
                completion-count: u0
            }
        )
        (var-set next-module-id (+ module-id u1))
        (ok module-id)
    )
)

;; Start a learning module with adaptive difficulty
(define-public (start-module (module-id uint))
    (let (
        (student-id tx-sender)
        (session-id (var-get next-session-id))
    )
        (asserts! (var-get platform-active) err-module-not-active)
        (asserts! (is-student-registered student-id) err-unauthorized)
        (asserts! (is-module-active module-id) err-not-found)
        (asserts! (is-none (map-get? student-progress { student-id: student-id, module-id: module-id })) err-already-exists)
        
        (map-set student-progress
            { student-id: student-id, module-id: module-id }
            {
                start-date: stacks-block-height,
                completion-date: none,
                current-progress: u0,
                quiz-scores: (list),
                time-spent: u0,
                difficulty-adjustments: u0,
                status: "in-progress"
            }
        )
        
        (map-set tutoring-sessions
            { session-id: session-id }
            {
                student-id: student-id,
                module-id: module-id,
                start-time: stacks-block-height,
                end-time: none,
                interaction-count: u0,
                hints-used: u0,
                session-score: u0,
                adaptive-changes: (list)
            }
        )
        
        (var-set next-session-id (+ session-id u1))
        (ok session-id)
    )
)

;; Submit quiz results and update progress
(define-public (submit-quiz-result (module-id uint) (score uint))
    (let (
        (student-id tx-sender)
        (current-progress (unwrap! (map-get? student-progress { student-id: student-id, module-id: module-id }) err-not-found))
        (current-scores (get quiz-scores current-progress))
        (new-progress (+ (get current-progress current-progress) u10))
    )
        (asserts! (var-get platform-active) err-module-not-active)
        (asserts! (is-student-registered student-id) err-unauthorized)
        (asserts! (<= score u100) err-invalid-progress)
        
        (map-set student-progress
            { student-id: student-id, module-id: module-id }
            (merge current-progress {
                current-progress: (if (<= new-progress u100) new-progress u100),
                quiz-scores: (unwrap! (as-max-len? (append current-scores score) u20) err-invalid-progress),
                status: (if (<= new-progress u100) "in-progress" "completed")
            })
        )
        
        (update-performance-metrics student-id score)
        (ok "Quiz result submitted and progress updated")
    )
)

;; Complete a learning module
(define-public (complete-module (module-id uint) (final-score uint))
    (let (
        (student-id tx-sender)
        (current-progress (unwrap! (map-get? student-progress { student-id: student-id, module-id: module-id }) err-not-found))
        (student-info (unwrap! (map-get? students { student-id: student-id }) err-not-found))
        (module-info (unwrap! (map-get? learning-modules { module-id: module-id }) err-not-found))
        (achievement-id (var-get next-achievement-id))
    )
        (asserts! (var-get platform-active) err-module-not-active)
        (asserts! (is-student-registered student-id) err-unauthorized)
        (asserts! (<= final-score u100) err-invalid-progress)
        
        ;; Update module completion
        (map-set student-progress
            { student-id: student-id, module-id: module-id }
            (merge current-progress {
                completion-date: (some stacks-block-height),
                current-progress: u100,
                status: "completed"
            })
        )
        
        ;; Update student statistics
        (map-set students
            { student-id: student-id }
            (merge student-info {
                total-modules-completed: (+ (get total-modules-completed student-info) u1),
                current-level: (+ (get current-level student-info) u1)
            })
        )
        
        ;; Update module completion count
        (map-set learning-modules
            { module-id: module-id }
            (merge module-info {
                completion-count: (+ (get completion-count module-info) u1)
            })
        )
        
        ;; Award achievement for completion
        (if (>= final-score u90)
            (begin
                (map-set learning-achievements
                    { student-id: student-id, achievement-id: achievement-id }
                    {
                        achievement-type: "excellence",
                        description: "Completed module with excellence",
                        earned-date: stacks-block-height,
                        points-awarded: u100,
                        badge-level: u3
                    }
                )
                (var-set next-achievement-id (+ achievement-id u1))
            )
            (if (>= final-score u70)
                (begin
                    (map-set learning-achievements
                        { student-id: student-id, achievement-id: achievement-id }
                        {
                            achievement-type: "proficiency",
                            description: "Completed module with proficiency",
                            earned-date: stacks-block-height,
                            points-awarded: u75,
                            badge-level: u2
                        }
                    )
                    (var-set next-achievement-id (+ achievement-id u1))
                )
                (begin
                    (map-set learning-achievements
                        { student-id: student-id, achievement-id: achievement-id }
                        {
                            achievement-type: "completion",
                            description: "Successfully completed module",
                            earned-date: stacks-block-height,
                            points-awarded: u50,
                            badge-level: u1
                        }
                    )
                    (var-set next-achievement-id (+ achievement-id u1))
                )
            )
        )
        
        (update-performance-metrics student-id final-score)
        (ok "Module completed successfully with achievement awarded")
    )
)

;; Get student information
(define-read-only (get-student-info (student-id principal))
    (map-get? students { student-id: student-id })
)

;; Get learning module information
(define-read-only (get-module-info (module-id uint))
    (map-get? learning-modules { module-id: module-id })
)

;; Get student progress for a specific module
(define-read-only (get-student-progress (student-id principal) (module-id uint))
    (map-get? student-progress { student-id: student-id, module-id: module-id })
)

;; Get adaptive settings for a student
(define-read-only (get-adaptive-settings (student-id principal))
    (map-get? adaptive-settings { student-id: student-id })
)

;; Get student achievements
(define-read-only (get-student-achievements (student-id principal) (achievement-id uint))
    (map-get? learning-achievements { student-id: student-id, achievement-id: achievement-id })
)

;; Get platform statistics
(define-read-only (get-platform-stats)
    {
        total-students: (var-get total-students),
        next-module-id: (var-get next-module-id),
        next-achievement-id: (var-get next-achievement-id),
        platform-active: (var-get platform-active)
    }
)
