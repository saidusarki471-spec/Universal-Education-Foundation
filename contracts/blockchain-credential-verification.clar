;; Blockchain Credential Verification Contract
;; Tamper-proof, globally recognized skill and education certification system
;; Handles secure issuance and verification of educational credentials

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-already-exists (err u203))
(define-constant err-invalid-credential (err u204))
(define-constant err-expired-credential (err u205))
(define-constant err-revoked-credential (err u206))
(define-constant err-institution-not-authorized (err u207))
(define-constant err-invalid-signature (err u208))

;; Data Maps and Variables
(define-map authorized-institutions
    { institution-id: principal }
    {
        name: (string-ascii 200),
        website: (string-ascii 100),
        country: (string-ascii 50),
        authorization-date: uint,
        reputation-score: uint,
        active: bool,
        total-credentials-issued: uint,
        verified-credentials: uint
    }
)

(define-map educational-credentials
    { credential-id: (buff 32) }
    {
        student-id: principal,
        institution-id: principal,
        credential-type: (string-ascii 100),
        subject-area: (string-ascii 200),
        achievement-level: (string-ascii 50),
        grade-score: uint,
        issue-date: uint,
        expiry-date: (optional uint),
        verification-hash: (buff 32),
        metadata-uri: (string-ascii 200),
        status: (string-ascii 20),
        verification-count: uint
    }
)

(define-map skill-certifications
    { certification-id: (buff 32) }
    {
        holder-id: principal,
        issuer-id: principal,
        skill-name: (string-ascii 150),
        proficiency-level: uint,
        assessment-score: uint,
        practical-hours: uint,
        certification-date: uint,
        valid-until: uint,
        renewal-required: bool,
        verification-proof: (buff 64),
        status: (string-ascii 20)
    }
)

(define-map credential-verifications
    { verification-id: uint }
    {
        credential-id: (buff 32),
        verifier-id: principal,
        verification-date: uint,
        verification-purpose: (string-ascii 100),
        result: (string-ascii 20),
        confidence-score: uint,
        notes: (optional (string-ascii 500))
    }
)

(define-map institution-reputation
    { institution-id: principal, period: uint }
    {
        credentials-issued: uint,
        successful-verifications: uint,
        failed-verifications: uint,
        disputes-raised: uint,
        disputes-resolved: uint,
        reputation-change: int
    }
)

(define-map credential-disputes
    { dispute-id: uint }
    {
        credential-id: (buff 32),
        disputant-id: principal,
        dispute-reason: (string-ascii 200),
        evidence-hash: (buff 32),
        submission-date: uint,
        resolution-date: (optional uint),
        status: (string-ascii 30),
        resolution: (optional (string-ascii 500))
    }
)

(define-map accreditation-bodies
    { accreditor-id: principal }
    {
        name: (string-ascii 150),
        jurisdiction: (string-ascii 100),
        recognition-level: uint,
        authorization-date: uint,
        institutions-accredited: (list 50 principal),
        active: bool
    }
)

;; Data Variables
(define-data-var next-verification-id uint u1)
(define-data-var next-dispute-id uint u1)
(define-data-var total-institutions uint u0)
(define-data-var total-credentials uint u0)
(define-data-var system-active bool true)
(define-data-var min-reputation-score uint u70)

;; Private Functions

(define-private (is-owner (sender principal))
    (is-eq sender contract-owner)
)

(define-private (is-institution-authorized (institution-id principal))
    (match (map-get? authorized-institutions { institution-id: institution-id })
        institution-data (get active institution-data)
        false
    )
)

(define-private (is-credential-valid (credential-id (buff 32)))
    (match (map-get? educational-credentials { credential-id: credential-id })
        credential-data 
        (and 
            (is-eq (get status credential-data) "active")
            (match (get expiry-date credential-data)
                expiry (>= expiry stacks-block-height)
                true
            )
        )
        false
    )
)

(define-private (calculate-reputation-score (institution-id principal))
    (let (
        (current-period (/ stacks-block-height u52560)) ;; Approximate annual periods
        (reputation-data (default-to 
            { credentials-issued: u0, successful-verifications: u0, failed-verifications: u0, 
              disputes-raised: u0, disputes-resolved: u0, reputation-change: 0 }
            (map-get? institution-reputation { institution-id: institution-id, period: current-period })
        ))
        (success-rate (if (> (get credentials-issued reputation-data) u0)
            (/ (* (get successful-verifications reputation-data) u100) 
               (+ (get successful-verifications reputation-data) (get failed-verifications reputation-data)))
            u50
        ))
        (dispute-resolution-rate (if (> (get disputes-raised reputation-data) u0)
            (/ (* (get disputes-resolved reputation-data) u100) (get disputes-raised reputation-data))
            u100
        ))
    )
        (/ (+ success-rate dispute-resolution-rate) u2)
    )
)

(define-private (generate-credential-hash (student-id principal) (institution-id principal) 
                                         (credential-type (string-ascii 100)) (issue-date uint))
    (keccak256 (concat 
        (concat (unwrap-panic (to-consensus-buff? student-id))
                (unwrap-panic (to-consensus-buff? institution-id)))
        (concat (unwrap-panic (to-consensus-buff? credential-type))
                (unwrap-panic (to-consensus-buff? issue-date)))
    ))
)

(define-private (update-institution-stats (institution-id principal) (verification-result (string-ascii 20)))
    (let (
        (current-period (/ stacks-block-height u52560))
        (current-stats (default-to 
            { credentials-issued: u0, successful-verifications: u0, failed-verifications: u0,
              disputes-raised: u0, disputes-resolved: u0, reputation-change: 0 }
            (map-get? institution-reputation { institution-id: institution-id, period: current-period })
        ))
        (new-stats (if (is-eq verification-result "verified")
            (merge current-stats { successful-verifications: (+ (get successful-verifications current-stats) u1) })
            (merge current-stats { failed-verifications: (+ (get failed-verifications current-stats) u1) })
        ))
    )
        (map-set institution-reputation
            { institution-id: institution-id, period: current-period }
            new-stats
        )
    )
)

;; Public Functions

;; Initialize the system
(define-public (initialize)
    (begin
        (asserts! (is-owner tx-sender) err-owner-only)
        (var-set system-active true)
        (ok "Blockchain Credential Verification System initialized successfully")
    )
)

;; Register and authorize an educational institution
(define-public (register-institution 
    (name (string-ascii 200))
    (website (string-ascii 100))
    (country (string-ascii 50))
)
    (let (
        (institution-id tx-sender)
    )
        (asserts! (var-get system-active) err-unauthorized)
        (asserts! (not (is-some (map-get? authorized-institutions { institution-id: institution-id }))) err-already-exists)
        (map-set authorized-institutions
            { institution-id: institution-id }
            {
                name: name,
                website: website,
                country: country,
                authorization-date: stacks-block-height,
                reputation-score: u75,
                active: true,
                total-credentials-issued: u0,
                verified-credentials: u0
            }
        )
        (var-set total-institutions (+ (var-get total-institutions) u1))
        (ok "Institution registered and authorized successfully")
    )
)

;; Issue an educational credential
(define-public (issue-credential
    (student-id principal)
    (credential-type (string-ascii 100))
    (subject-area (string-ascii 200))
    (achievement-level (string-ascii 50))
    (grade-score uint)
    (expiry-date (optional uint))
    (metadata-uri (string-ascii 200))
)
    (let (
        (institution-id tx-sender)
        (credential-id (generate-credential-hash student-id institution-id credential-type stacks-block-height))
        (verification-hash (keccak256 (concat credential-id (unwrap-panic (to-consensus-buff? grade-score)))))
        (institution-data (unwrap! (map-get? authorized-institutions { institution-id: institution-id }) err-institution-not-authorized))
    )
        (asserts! (var-get system-active) err-unauthorized)
        (asserts! (is-institution-authorized institution-id) err-institution-not-authorized)
        (asserts! (>= (get reputation-score institution-data) (var-get min-reputation-score)) err-unauthorized)
        (asserts! (<= grade-score u100) err-invalid-credential)
        (asserts! (is-none (map-get? educational-credentials { credential-id: credential-id })) err-already-exists)
        
        (map-set educational-credentials
            { credential-id: credential-id }
            {
                student-id: student-id,
                institution-id: institution-id,
                credential-type: credential-type,
                subject-area: subject-area,
                achievement-level: achievement-level,
                grade-score: grade-score,
                issue-date: stacks-block-height,
                expiry-date: expiry-date,
                verification-hash: verification-hash,
                metadata-uri: metadata-uri,
                status: "active",
                verification-count: u0
            }
        )
        
        ;; Update institution statistics
        (map-set authorized-institutions
            { institution-id: institution-id }
            (merge institution-data {
                total-credentials-issued: (+ (get total-credentials-issued institution-data) u1)
            })
        )
        
        (var-set total-credentials (+ (var-get total-credentials) u1))
        (ok credential-id)
    )
)

;; Issue a skill certification
(define-public (issue-skill-certification
    (holder-id principal)
    (skill-name (string-ascii 150))
    (proficiency-level uint)
    (assessment-score uint)
    (practical-hours uint)
    (valid-until uint)
)
    (let (
        (issuer-id tx-sender)
        (certification-id (keccak256 (concat 
            (concat (unwrap-panic (to-consensus-buff? holder-id))
                   (unwrap-panic (to-consensus-buff? issuer-id)))
            (concat (unwrap-panic (to-consensus-buff? skill-name))
                   (unwrap-panic (to-consensus-buff? stacks-block-height)))
        )))
        (verification-proof (keccak256 (concat certification-id (unwrap-panic (to-consensus-buff? assessment-score)))))
    )
        (asserts! (var-get system-active) err-unauthorized)
        (asserts! (is-institution-authorized issuer-id) err-institution-not-authorized)
        (asserts! (and (>= proficiency-level u1) (<= proficiency-level u5)) err-invalid-credential)
        (asserts! (<= assessment-score u100) err-invalid-credential)
        (asserts! (> valid-until stacks-block-height) err-invalid-credential)
        (asserts! (is-none (map-get? skill-certifications { certification-id: certification-id })) err-already-exists)
        
        (map-set skill-certifications
            { certification-id: certification-id }
            {
                holder-id: holder-id,
                issuer-id: issuer-id,
                skill-name: skill-name,
                proficiency-level: proficiency-level,
                assessment-score: assessment-score,
                practical-hours: practical-hours,
                certification-date: stacks-block-height,
                valid-until: valid-until,
                renewal-required: (< valid-until (+ stacks-block-height u105120)), ;; 2 years
                verification-proof: verification-proof,
                status: "active"
            }
        )
        
        (ok certification-id)
    )
)

;; Verify a credential
(define-public (verify-credential 
    (credential-id (buff 32))
    (verification-purpose (string-ascii 100))
)
    (let (
        (verifier-id tx-sender)
        (verification-id (var-get next-verification-id))
        (credential-data (unwrap! (map-get? educational-credentials { credential-id: credential-id }) err-not-found))
        (is-valid (is-credential-valid credential-id))
        (verification-result (if is-valid "verified" "invalid"))
        (confidence-score (if is-valid u95 u0))
    )
        (asserts! (var-get system-active) err-unauthorized)
        
        (map-set credential-verifications
            { verification-id: verification-id }
            {
                credential-id: credential-id,
                verifier-id: verifier-id,
                verification-date: stacks-block-height,
                verification-purpose: verification-purpose,
                result: verification-result,
                confidence-score: confidence-score,
                notes: none
            }
        )
        
        ;; Update credential verification count
        (map-set educational-credentials
            { credential-id: credential-id }
            (merge credential-data {
                verification-count: (+ (get verification-count credential-data) u1)
            })
        )
        
        ;; Update institution statistics
        (update-institution-stats (get institution-id credential-data) verification-result)
        
        (var-set next-verification-id (+ verification-id u1))
        (ok {
            verification-id: verification-id,
            result: verification-result,
            confidence-score: confidence-score,
            credential-valid: is-valid
        })
    )
)

;; Revoke a credential
(define-public (revoke-credential (credential-id (buff 32)) (reason (string-ascii 200)))
    (let (
        (credential-data (unwrap! (map-get? educational-credentials { credential-id: credential-id }) err-not-found))
    )
        (asserts! (var-get system-active) err-unauthorized)
        (asserts! (or (is-eq tx-sender (get institution-id credential-data)) (is-owner tx-sender)) err-unauthorized)
        (asserts! (not (is-eq (get status credential-data) "revoked")) err-revoked-credential)
        
        (map-set educational-credentials
            { credential-id: credential-id }
            (merge credential-data {
                status: "revoked"
            })
        )
        
        (ok "Credential revoked successfully")
    )
)

;; Submit a dispute against a credential
(define-public (submit-dispute 
    (credential-id (buff 32))
    (dispute-reason (string-ascii 200))
    (evidence-hash (buff 32))
)
    (let (
        (dispute-id (var-get next-dispute-id))
        (disputant-id tx-sender)
    )
        (asserts! (var-get system-active) err-unauthorized)
        (asserts! (is-some (map-get? educational-credentials { credential-id: credential-id })) err-not-found)
        
        (map-set credential-disputes
            { dispute-id: dispute-id }
            {
                credential-id: credential-id,
                disputant-id: disputant-id,
                dispute-reason: dispute-reason,
                evidence-hash: evidence-hash,
                submission-date: stacks-block-height,
                resolution-date: none,
                status: "pending",
                resolution: none
            }
        )
        
        (var-set next-dispute-id (+ dispute-id u1))
        (ok dispute-id)
    )
)

;; Read-only Functions

;; Get credential information
(define-read-only (get-credential (credential-id (buff 32)))
    (map-get? educational-credentials { credential-id: credential-id })
)

;; Get skill certification information
(define-read-only (get-skill-certification (certification-id (buff 32)))
    (map-get? skill-certifications { certification-id: certification-id })
)

;; Get institution information
(define-read-only (get-institution (institution-id principal))
    (map-get? authorized-institutions { institution-id: institution-id })
)

;; Get verification record
(define-read-only (get-verification (verification-id uint))
    (map-get? credential-verifications { verification-id: verification-id })
)

;; Get dispute information
(define-read-only (get-dispute (dispute-id uint))
    (map-get? credential-disputes { dispute-id: dispute-id })
)

;; Check if credential is valid
(define-read-only (is-valid-credential (credential-id (buff 32)))
    (is-credential-valid credential-id)
)

;; Get institution reputation score
(define-read-only (get-institution-reputation (institution-id principal))
    (calculate-reputation-score institution-id)
)

;; Get system statistics
(define-read-only (get-system-stats)
    {
        total-institutions: (var-get total-institutions),
        total-credentials: (var-get total-credentials),
        next-verification-id: (var-get next-verification-id),
        next-dispute-id: (var-get next-dispute-id),
        system-active: (var-get system-active),
        min-reputation-score: (var-get min-reputation-score)
    }
)
