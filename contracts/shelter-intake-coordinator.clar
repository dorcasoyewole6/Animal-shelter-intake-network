;; Animal Shelter Intake Network Coordinator
;; Manages animal intake, foster placements, medical treatments, and adoptions

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-foster-full (err u105))
(define-constant err-not-available (err u106))
(define-constant err-invalid-input (err u107))

;; Animal Status Types
(define-constant status-intake u1)
(define-constant status-in-shelter u2)
(define-constant status-in-foster u3)
(define-constant status-available u4)
(define-constant status-pending-adoption u5)
(define-constant status-adopted u6)

;; Data Variables
(define-data-var animal-id-nonce uint u0)
(define-data-var foster-id-nonce uint u0)
(define-data-var medical-record-nonce uint u0)
(define-data-var adoption-id-nonce uint u0)
(define-data-var total-animals-rescued uint u0)
(define-data-var total-adoptions-completed uint u0)

;; Data Maps
(define-map animals
    { animal-id: uint }
    {
        name: (string-ascii 50),
        species: (string-ascii 20),
        breed: (string-ascii 50),
        age: uint,
        gender: (string-ascii 10),
        intake-date: uint,
        status: uint,
        foster-id: (optional uint),
        medical-needs: (string-ascii 200),
        behavioral-notes: (string-ascii 200),
        intake-source: (string-ascii 100),
        registered-by: principal
    }
)

(define-map foster-families
    { foster-id: uint }
    {
        family-address: principal,
        max-capacity: uint,
        current-count: uint,
        specializations: (string-ascii 100),
        registration-date: uint,
        total-fostered: uint,
        active: bool
    }
)

(define-map medical-records
    { record-id: uint }
    {
        animal-id: uint,
        treatment-date: uint,
        treatment-type: (string-ascii 100),
        veterinarian: principal,
        medications: (string-ascii 200),
        vaccination-status: (string-ascii 100),
        cost: uint,
        follow-up-required: bool,
        notes: (string-ascii 300)
    }
)

(define-map adoption-applications
    { application-id: uint }
    {
        animal-id: uint,
        applicant: principal,
        application-date: uint,
        status: (string-ascii 20),
        screening-notes: (string-ascii 300),
        adoption-date: (optional uint),
        follow-up-date: (optional uint),
        approved-by: (optional principal)
    }
)

(define-map staff-roles
    { staff-member: principal }
    { role: (string-ascii 30), authorized: bool }
)

(define-map animal-medical-history
    { animal-id: uint }
    { record-ids: (list 50 uint) }
)

(define-map foster-placements
    { foster-id: uint }
    { animal-ids: (list 20 uint) }
)

;; Authorization Functions
(define-private (is-contract-owner)
    (is-eq tx-sender contract-owner)
)

(define-private (is-authorized-staff)
    (match (map-get? staff-roles { staff-member: tx-sender })
        staff-info (get authorized staff-info)
        false
    )
)

(define-private (can-modify-animal)
    (or (is-contract-owner) (is-authorized-staff))
)

;; Staff Management
(define-public (authorize-staff (staff principal) (role (string-ascii 30)))
    (begin
        (asserts! (is-contract-owner) err-owner-only)
        (ok (map-set staff-roles
            { staff-member: staff }
            { role: role, authorized: true }
        ))
    )
)

(define-public (revoke-staff (staff principal))
    (begin
        (asserts! (is-contract-owner) err-owner-only)
        (ok (map-set staff-roles
            { staff-member: staff }
            { role: "", authorized: false }
        ))
    )
)

;; Animal Registration
(define-public (register-animal
    (name (string-ascii 50))
    (species (string-ascii 20))
    (breed (string-ascii 50))
    (age uint)
    (gender (string-ascii 10))
    (medical-needs (string-ascii 200))
    (behavioral-notes (string-ascii 200))
    (intake-source (string-ascii 100))
)
    (let
        (
            (new-id (+ (var-get animal-id-nonce) u1))
            (current-block block-height)
        )
        (asserts! (can-modify-animal) err-unauthorized)
        (asserts! (> (len name) u0) err-invalid-input)
        
        (map-set animals
            { animal-id: new-id }
            {
                name: name,
                species: species,
                breed: breed,
                age: age,
                gender: gender,
                intake-date: current-block,
                status: status-intake,
                foster-id: none,
                medical-needs: medical-needs,
                behavioral-notes: behavioral-notes,
                intake-source: intake-source,
                registered-by: tx-sender
            }
        )
        
        (var-set animal-id-nonce new-id)
        (var-set total-animals-rescued (+ (var-get total-animals-rescued) u1))
        (ok new-id)
    )
)

;; Foster Family Management
(define-public (register-foster-family
    (max-capacity uint)
    (specializations (string-ascii 100))
)
    (let
        (
            (new-id (+ (var-get foster-id-nonce) u1))
            (current-block block-height)
        )
        (asserts! (> max-capacity u0) err-invalid-input)
        
        (map-set foster-families
            { foster-id: new-id }
            {
                family-address: tx-sender,
                max-capacity: max-capacity,
                current-count: u0,
                specializations: specializations,
                registration-date: current-block,
                total-fostered: u0,
                active: true
            }
        )
        
        (map-set foster-placements
            { foster-id: new-id }
            { animal-ids: (list) }
        )
        
        (var-set foster-id-nonce new-id)
        (ok new-id)
    )
)

;; Place Animal in Foster Care
(define-public (place-in-foster (animal-id uint) (foster-id uint))
    (let
        (
            (animal-data (unwrap! (map-get? animals { animal-id: animal-id }) err-not-found))
            (foster-data (unwrap! (map-get? foster-families { foster-id: foster-id }) err-not-found))
            (placements (default-to { animal-ids: (list) } (map-get? foster-placements { foster-id: foster-id })))
        )
        (asserts! (can-modify-animal) err-unauthorized)
        (asserts! (get active foster-data) err-unauthorized)
        (asserts! (< (get current-count foster-data) (get max-capacity foster-data)) err-foster-full)
        (asserts! (or 
            (is-eq (get status animal-data) status-in-shelter)
            (is-eq (get status animal-data) status-intake)
        ) err-invalid-status)
        
        ;; Update animal status
        (map-set animals
            { animal-id: animal-id }
            (merge animal-data { 
                status: status-in-foster, 
                foster-id: (some foster-id) 
            })
        )
        
        ;; Update foster family count
        (map-set foster-families
            { foster-id: foster-id }
            (merge foster-data {
                current-count: (+ (get current-count foster-data) u1),
                total-fostered: (+ (get total-fostered foster-data) u1)
            })
        )
        
        ;; Add to placements
        (map-set foster-placements
            { foster-id: foster-id }
            { animal-ids: (unwrap-panic (as-max-len? (append (get animal-ids placements) animal-id) u20)) }
        )
        
        (ok true)
    )
)

;; Medical Treatment Recording
(define-public (record-medical-treatment
    (animal-id uint)
    (treatment-type (string-ascii 100))
    (medications (string-ascii 200))
    (vaccination-status (string-ascii 100))
    (cost uint)
    (follow-up-required bool)
    (notes (string-ascii 300))
)
    (let
        (
            (new-record-id (+ (var-get medical-record-nonce) u1))
            (current-block block-height)
            (animal-exists (is-some (map-get? animals { animal-id: animal-id })))
            (history (default-to { record-ids: (list) } (map-get? animal-medical-history { animal-id: animal-id })))
        )
        (asserts! animal-exists err-not-found)
        (asserts! (can-modify-animal) err-unauthorized)
        
        (map-set medical-records
            { record-id: new-record-id }
            {
                animal-id: animal-id,
                treatment-date: current-block,
                treatment-type: treatment-type,
                veterinarian: tx-sender,
                medications: medications,
                vaccination-status: vaccination-status,
                cost: cost,
                follow-up-required: follow-up-required,
                notes: notes
            }
        )
        
        ;; Update medical history
        (map-set animal-medical-history
            { animal-id: animal-id }
            { record-ids: (unwrap-panic (as-max-len? (append (get record-ids history) new-record-id) u50)) }
        )
        
        (var-set medical-record-nonce new-record-id)
        (ok new-record-id)
    )
)

;; Adoption Application
(define-public (submit-adoption-application (animal-id uint) (applicant-notes (string-ascii 300)))
    (let
        (
            (new-app-id (+ (var-get adoption-id-nonce) u1))
            (current-block block-height)
            (animal-data (unwrap! (map-get? animals { animal-id: animal-id }) err-not-found))
        )
        (asserts! (is-eq (get status animal-data) status-available) err-not-available)
        
        (map-set adoption-applications
            { application-id: new-app-id }
            {
                animal-id: animal-id,
                applicant: tx-sender,
                application-date: current-block,
                status: "pending",
                screening-notes: applicant-notes,
                adoption-date: none,
                follow-up-date: none,
                approved-by: none
            }
        )
        
        ;; Update animal status
        (map-set animals
            { animal-id: animal-id }
            (merge animal-data { status: status-pending-adoption })
        )
        
        (var-set adoption-id-nonce new-app-id)
        (ok new-app-id)
    )
)

;; Complete Adoption
(define-public (complete-adoption (application-id uint))
    (let
        (
            (app-data (unwrap! (map-get? adoption-applications { application-id: application-id }) err-not-found))
            (animal-data (unwrap! (map-get? animals { animal-id: (get animal-id app-data) }) err-not-found))
            (current-block block-height)
        )
        (asserts! (can-modify-animal) err-unauthorized)
        (asserts! (is-eq (get status app-data) "pending") err-invalid-status)
        
        ;; Update application
        (map-set adoption-applications
            { application-id: application-id }
            (merge app-data {
                status: "approved",
                adoption-date: (some current-block),
                approved-by: (some tx-sender)
            })
        )
        
        ;; Update animal status
        (map-set animals
            { animal-id: (get animal-id app-data) }
            (merge animal-data { status: status-adopted })
        )
        
        ;; If in foster, release from foster
        (match (get foster-id animal-data)
            fid (begin
                (let ((foster-data (unwrap-panic (map-get? foster-families { foster-id: fid }))))
                    (map-set foster-families
                        { foster-id: fid }
                        (merge foster-data {
                            current-count: (if (> (get current-count foster-data) u0) 
                                (- (get current-count foster-data) u1) 
                                u0)
                        })
                    )
                )
                true
            )
            true
        )
        
        (var-set total-adoptions-completed (+ (var-get total-adoptions-completed) u1))
        (ok true)
    )
)

;; Update Animal Status
(define-public (update-animal-status (animal-id uint) (new-status uint))
    (let
        (
            (animal-data (unwrap! (map-get? animals { animal-id: animal-id }) err-not-found))
        )
        (asserts! (can-modify-animal) err-unauthorized)
        (asserts! (<= new-status status-adopted) err-invalid-status)
        
        (ok (map-set animals
            { animal-id: animal-id }
            (merge animal-data { status: new-status })
        ))
    )
)

;; Read-Only Functions
(define-read-only (get-animal-details (animal-id uint))
    (ok (map-get? animals { animal-id: animal-id }))
)

(define-read-only (get-foster-family (foster-id uint))
    (ok (map-get? foster-families { foster-id: foster-id }))
)

(define-read-only (get-medical-record (record-id uint))
    (ok (map-get? medical-records { record-id: record-id }))
)

(define-read-only (get-adoption-application (application-id uint))
    (ok (map-get? adoption-applications { application-id: application-id }))
)

(define-read-only (get-animal-medical-history (animal-id uint))
    (ok (map-get? animal-medical-history { animal-id: animal-id }))
)

(define-read-only (get-foster-placements (foster-id uint))
    (ok (map-get? foster-placements { foster-id: foster-id }))
)

(define-read-only (get-staff-role (staff principal))
    (ok (map-get? staff-roles { staff-member: staff }))
)

(define-read-only (get-statistics)
    (ok {
        total-animals: (var-get animal-id-nonce),
        total-rescued: (var-get total-animals-rescued),
        total-adoptions: (var-get total-adoptions-completed),
        total-foster-families: (var-get foster-id-nonce),
        total-medical-records: (var-get medical-record-nonce)
    })
)

(define-read-only (get-foster-capacity (foster-id uint))
    (match (map-get? foster-families { foster-id: foster-id })
        foster-data (ok {
            available: (- (get max-capacity foster-data) (get current-count foster-data)),
            max-capacity: (get max-capacity foster-data),
            current-count: (get current-count foster-data)
        })
        err-not-found
    )
)

