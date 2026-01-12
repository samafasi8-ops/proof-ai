;; ai-model-tracker
;; AI Model Provenance Tracker - Certify and track AI model origins on Stacks blockchain

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_MODEL_NOT_FOUND (err u101))
(define-constant ERR_INVALID_INPUT (err u102))
(define-constant ERR_MODEL_EXISTS (err u103))
(define-constant ERR_CERTIFICATE_NOT_FOUND (err u104))
(define-constant ERR_INVALID_VERSION (err u105))
(define-constant ERR_INSUFFICIENT_PERMISSIONS (err u106))

;; data maps and vars
(define-data-var next-model-id uint u1)
(define-data-var next-certificate-id uint u1)
(define-data-var contract-paused bool false)
(define-data-var registration-fee uint u1000000) ;; 1 STX in microSTX

;; Model registry - stores core model information
(define-map models 
  { model-id: uint }
  {
    creator: principal,
    name: (string-ascii 64),
    description: (string-ascii 256),
    version: (string-ascii 16),
    created-at: uint,
    training-data-hash: (buff 32),
    architecture: (string-ascii 128),
    is-verified: bool,
    parent-model-id: (optional uint),
    total-versions: uint
  }
)

;; Model versions - tracks version history
(define-map model-versions
  { model-id: uint, version: (string-ascii 16) }
  {
    version-id: uint,
    created-at: uint,
    changes: (string-ascii 256),
    performance-score: uint,
    validation-hash: (buff 32)
  }
)

;; Provenance certificates - immutable provenance records
(define-map provenance-certificates
  { certificate-id: uint }
  {
    model-id: uint,
    issuer: principal,
    issued-at: uint,
    training-details: (string-ascii 512),
    data-sources: (list 10 (string-ascii 128)),
    verification-hash: (buff 32),
    is-valid: bool
  }
)

;; Training data sources - references to training data
(define-map training-data-sources
  { model-id: uint, source-id: uint }
  {
    source-name: (string-ascii 64),
    source-hash: (buff 32),
    data-size: uint,
    added-at: uint,
    verified: bool
  }
)

;; Creator model registry - maps creators to their models
(define-map creator-models
  { creator: principal, model-index: uint }
  { model-id: uint }
)

;; Model performance metrics
(define-map model-metrics
  { model-id: uint }
  {
    accuracy: uint,
    precision: uint,
    recall: uint,
    f1-score: uint,
    last-updated: uint,
    validator: principal
  }
)

;; Certification authorities - trusted entities that can verify models
(define-map certification-authorities
  { authority: principal }
  {
    name: (string-ascii 64),
    active: bool,
    certificates-issued: uint,
    added-at: uint
  }
)

;; private functions
(define-private (is-contract-owner (caller principal))
  (is-eq caller CONTRACT_OWNER)
)

(define-private (is-model-creator (model-id uint) (caller principal))
  (match (map-get? models { model-id: model-id })
    model-data (is-eq (get creator model-data) caller)
    false
  )
)

(define-private (increment-model-id)
  (let ((current-id (var-get next-model-id)))
    (var-set next-model-id (+ current-id u1))
    current-id
  )
)

(define-private (increment-certificate-id)
  (let ((current-id (var-get next-certificate-id)))
    (var-set next-certificate-id (+ current-id u1))
    current-id
  )
)

(define-private (validate-string-length (str (string-ascii 256)) (max-len uint))
  (< (len str) max-len)
)

(define-private (calculate-model-hash (name (string-ascii 64)) (version (string-ascii 16)) (creator principal))
  (keccak256 (concat (concat (unwrap-panic (to-consensus-buff? name)) 
                             (unwrap-panic (to-consensus-buff? version)))
                     (unwrap-panic (to-consensus-buff? creator))))
)

;; public functions

;; Register a new AI model
(define-public (register-model 
    (name (string-ascii 64))
    (description (string-ascii 256))
    (version (string-ascii 16))
    (training-data-hash (buff 32))
    (architecture (string-ascii 128))
    (parent-model-id (optional uint)))
  (let ((model-id (increment-model-id))
        (caller tx-sender))
    (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
    (asserts! (and (> (len name) u0) (> (len version) u0)) ERR_INVALID_INPUT)
    (asserts! (validate-string-length description u256) ERR_INVALID_INPUT)
    
    ;; Validate parent model exists if provided
    (match parent-model-id
      parent-id (asserts! (is-some (map-get? models { model-id: parent-id })) ERR_MODEL_NOT_FOUND)
      true
    )
    
    ;; Store model information
    (map-set models
      { model-id: model-id }
      {
        creator: caller,
        name: name,
        description: description,
        version: version,
        created-at: stacks-block-height,
        training-data-hash: training-data-hash,
        architecture: architecture,
        is-verified: false,
        parent-model-id: parent-model-id,
        total-versions: u1
      }
    )
    
    ;; Store version information
    (map-set model-versions
      { model-id: model-id, version: version }
      {
        version-id: u1,
        created-at: stacks-block-height,
        changes: "Initial version",
        performance-score: u0,
        validation-hash: training-data-hash
      }
    )
    
    (ok model-id)
  )
)

;; Create a provenance certificate for a model
(define-public (create-provenance-certificate
    (model-id uint)
    (training-details (string-ascii 512))
    (data-sources (list 10 (string-ascii 128))))
  (let ((certificate-id (increment-certificate-id))
        (caller tx-sender))
    (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
    (asserts! (is-some (map-get? models { model-id: model-id })) ERR_MODEL_NOT_FOUND)
    (asserts! (> (len training-details) u0) ERR_INVALID_INPUT)
    
    (let ((verification-hash (keccak256 (concat 
                                          (unwrap-panic (to-consensus-buff? model-id))
                                          (unwrap-panic (to-consensus-buff? training-details))))))
      (map-set provenance-certificates
        { certificate-id: certificate-id }
        {
          model-id: model-id,
          issuer: caller,
          issued-at: stacks-block-height,
          training-details: training-details,
          data-sources: data-sources,
          verification-hash: verification-hash,
          is-valid: true
        }
      )
      
      (ok certificate-id)
    )
  )
)

;; Update model to new version
(define-public (update-model-version
    (model-id uint)
    (new-version (string-ascii 16))
    (changes (string-ascii 256))
    (performance-score uint)
    (validation-hash (buff 32)))
  (let ((caller tx-sender))
    (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
    (asserts! (is-model-creator model-id caller) ERR_UNAUTHORIZED)
    (asserts! (> (len new-version) u0) ERR_INVALID_INPUT)
    
    (match (map-get? models { model-id: model-id })
      model-data
      (let ((new-total-versions (+ (get total-versions model-data) u1)))
        ;; Update model total versions
        (map-set models
          { model-id: model-id }
          (merge model-data { 
            version: new-version,
            total-versions: new-total-versions
          })
        )
        
        ;; Add new version record
        (map-set model-versions
          { model-id: model-id, version: new-version }
          {
            version-id: new-total-versions,
            created-at: stacks-block-height,
            changes: changes,
            performance-score: performance-score,
            validation-hash: validation-hash
          }
        )
        
        (ok new-total-versions)
      )
      ERR_MODEL_NOT_FOUND
    )
  )
)

;; Verify model provenance (can be called by certification authorities)
(define-public (verify-model-provenance (model-id uint))
  (let ((caller tx-sender))
    (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
    (asserts! (is-some (map-get? models { model-id: model-id })) ERR_MODEL_NOT_FOUND)
    
    (match (map-get? models { model-id: model-id })
      model-data
      (let ((updated-model (merge model-data { is-verified: true })))
        (map-set models { model-id: model-id } updated-model)
        (ok true)
      )
      ERR_MODEL_NOT_FOUND
    )
  )
)

;; Add training data source to a model
(define-public (add-training-data-source
    (model-id uint)
    (source-name (string-ascii 64))
    (source-hash (buff 32))
    (data-size uint))
  (let ((caller tx-sender)
        (source-id stacks-block-height)) ;; Use block height as unique source ID
    (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
    (asserts! (is-model-creator model-id caller) ERR_UNAUTHORIZED)
    (asserts! (> (len source-name) u0) ERR_INVALID_INPUT)
    
    (map-set training-data-sources
      { model-id: model-id, source-id: source-id }
      {
        source-name: source-name,
        source-hash: source-hash,
        data-size: data-size,
        added-at: stacks-block-height,
        verified: false
      }
    )
    
    (ok source-id)
  )
)

;; Record model performance metrics
(define-public (certify-model-performance
    (model-id uint)
    (accuracy uint)
    (precision uint)
    (recall uint)
    (f1-score uint))
  (let ((caller tx-sender))
    (asserts! (not (var-get contract-paused)) ERR_UNAUTHORIZED)
    (asserts! (is-some (map-get? models { model-id: model-id })) ERR_MODEL_NOT_FOUND)
    (asserts! (and (<= accuracy u10000) (<= precision u10000) 
                   (<= recall u10000) (<= f1-score u10000)) ERR_INVALID_INPUT)
    
    (map-set model-metrics
      { model-id: model-id }
      {
        accuracy: accuracy,
        precision: precision,
        recall: recall,
        f1-score: f1-score,
        last-updated: stacks-block-height,
        validator: caller
      }
    )
    
    (ok true)
  )
)

;; Emergency pause contract (owner only)
(define-public (pause-contract)
  (begin
    (asserts! (is-contract-owner tx-sender) ERR_UNAUTHORIZED)
    (var-set contract-paused true)
    (ok true)
  )
)

;; Resume contract (owner only)
(define-public (resume-contract)
  (begin
    (asserts! (is-contract-owner tx-sender) ERR_UNAUTHORIZED)
    (var-set contract-paused false)
    (ok true)
  )
)

;; read-only functions

;; Get model information
(define-read-only (get-model-info (model-id uint))
  (map-get? models { model-id: model-id })
)

;; Get provenance certificate
(define-read-only (get-provenance-certificate (certificate-id uint))
  (map-get? provenance-certificates { certificate-id: certificate-id })
)

;; Get model version information
(define-read-only (get-model-version (model-id uint) (version (string-ascii 16)))
  (map-get? model-versions { model-id: model-id, version: version })
)

;; Check if model is verified
(define-read-only (is-model-verified (model-id uint))
  (match (map-get? models { model-id: model-id })
    model-data (ok (get is-verified model-data))
    ERR_MODEL_NOT_FOUND
  )
)

;; Get model metrics
(define-read-only (get-model-metrics (model-id uint))
  (map-get? model-metrics { model-id: model-id })
)

;; Get training data source
(define-read-only (get-training-data-source (model-id uint) (source-id uint))
  (map-get? training-data-sources { model-id: model-id, source-id: source-id })
)

;; Get contract status
(define-read-only (get-contract-status)
  {
    paused: (var-get contract-paused),
    total-models: (- (var-get next-model-id) u1),
    total-certificates: (- (var-get next-certificate-id) u1),
    registration-fee: (var-get registration-fee)
  }
)

