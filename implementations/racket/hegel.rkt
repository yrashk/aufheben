#lang racket/base
(require (only-in "floats.rkt" floats) "streams.rkt" racket/list "composite.rkt" "engine.rkt" "shrink.rkt" "blob.rkt")
(provide floats ipv4 ipv6 uuids cloned-draws characters tuple branch constant sampled sequence-of affine integers booleans weighted-booleans lists dependent counted-sum run replay
         check-property replay-property (struct-out exn:fail:property))
(define (integers lo hi)
  (unless (and (exact-integer? lo) (exact-integer? hi) (<= lo hi))
    (error 'integers "invalid bounds"))
  (hash 'kind "integer" 'lo lo 'hi hi))
(define (characters #:codec [codec "utf-8"] #:min-codepoint [lo 0]
                    #:max-codepoint [hi #x10ffff] #:include [include ""] #:exclude [exclude ""])
  (unless (and (exact-integer? lo) (exact-integer? hi) (<= 0 lo hi #x10ffff)
               (string? include) (string? exclude))
    (error 'characters "invalid character bounds or filters"))
  (hash 'kind "characters" 'codec codec 'min_codepoint lo 'max_codepoint hi
        'include_characters include 'exclude_characters exclude))
(define ipv4
  (case-lambda
    [() (hash 'kind "ipv4")]
    [(base prefix)
     (unless (and (exact-integer? base) (<= 0 base #xffffffff)
                  (exact-integer? prefix) (<= 0 prefix 32)
                  (zero? (bitwise-bit-field base 0 (- 32 prefix))))
       (error 'ipv4 "expected a canonical IPv4 network and prefix length"))
     (hash 'kind "ipv4" 'base base 'prefix prefix)]))
(define (ipv6 #:mixed? [mixed? #f])
  (unless (boolean? mixed?) (error 'ipv6 "expected a boolean"))
  (hash 'kind "ipv6" 'mixed mixed?))
(define (uuids #:version [version 0] #:allow-nil? [allow-nil? #f])
  (unless (and (exact-integer? version) (<= 0 version 5) (boolean? allow-nil?)
               (or (not allow-nil?) (zero? version)))
    (error 'uuids "expected version 0 through 5 with nil allowed only at version 0"))
  (hash 'kind "uuid" 'version version 'allow_nil allow-nil?))
(define (weighted-booleans p)
  (unless (and (real? p) (<= 0 p 1))
    (raise-argument-error 'weighted-booleans "real in [0, 1]" p))
  (hash 'kind "weighted" 'p (exact->inexact p)))
(define (booleans) (hash 'kind "boolean"))
(define (dependent lo hi) (hash-set (integers lo hi) 'kind "dependent"))
(define (lists ints minimum maximum)
  (unless (and (equal? "integer" (hash-ref ints 'kind))
               (exact-nonnegative-integer? minimum) (exact-nonnegative-integer? maximum)
               (<= minimum maximum))
    (error 'lists "expected integer generator and valid length bounds"))
  (hash-set* ints 'kind "list" 'minimum minimum 'maximum maximum))

(define (tuple . parts) (hash 'kind "tuple" 'parts parts))
(define (branch first second . others)
  (hash 'kind "branch" 'parts (list* first second others)))
(define (constant value) (hash 'kind "constant" 'value value))
(define (sampled options)
  (unless (pair? options) (error 'sampled "empty domain"))
  (hash 'kind "sample" 'values options))
(define (sequence-of element minimum maximum)
  (unless (and (exact-nonnegative-integer? minimum) (exact-nonnegative-integer? maximum)
               (<= minimum maximum))
    (error 'sequence-of "invalid size bounds"))
  (hash 'kind "sequence" 'element element 'minimum minimum 'maximum maximum))
(define (affine source scale offset)
  (unless (and (equal? "integer" (hash-ref source 'kind))
               (exact-integer? scale) (exact-integer? offset))
    (error 'affine "expected integer source, integer scale and integer offset"))
  (hash-set* source 'kind "affine" 'scale scale 'offset offset))

(define (cloned-draws ints steps #:shrink? [shrink? #f])
  (unless (and (equal? (hash-ref ints 'kind) "integer") (list? steps))
    (error 'cloned-draws "expected integer bounds and a schedule"))
  (define depths (make-vector (add1 (length steps)) 0))
  (define count 1)
  (define draw? #f)
  (define commands
    (for/list ([step steps])
      (unless (and (list? step)
                   (or (= (length step) 2)
                       (and (= (length step) 4) (eq? (car step) 'int)
                            (andmap exact-integer? (cddr step)) (<= (caddr step) (cadddr step))))
                   (memq (car step) '(clone int boolean))
                   (exact-nonnegative-integer? (cadr step)) (< (cadr step) count))
        (error 'cloned-draws "invalid step ~e" step))
      (cond [(eq? 'clone (car step))
             (define depth (add1 (vector-ref depths (cadr step))))
             (when (> depth 100) (error 'cloned-draws "depth limit"))
             (vector-set! depths count depth)
             (set! count (add1 count))]
            [else (set! draw? #t)])
      (cons (symbol->string (car step)) (cdr step))))
  (unless draw? (error 'cloned-draws "expected at least one draw"))
  (define plan (hash-set* ints 'kind "streams" 'steps commands))
  (if shrink? (hash-set plan 'shrink #t) plan))

;; Draw or replay a count followed by integer readings. The verdict concerns
;; the sum of the readings, while the count stays visible in the tape.
(define (counted-sum hi #:fail-at start #:fail-through [end #f]
                     #:multiple-of [divisor 1] #:sized? [shared? #f]
                     #:shrink? [shrink? #t])
  (unless (and (exact-nonnegative-integer? hi) (exact-integer? start)
               (or (not end) (exact-integer? end))
               (exact-positive-integer? divisor) (boolean? shared?) (boolean? shrink?))
    (error 'counted-sum "expected integer bounds and a positive divisor"))
  (define p (hash 'kind "counted-sum" 'lo 0 'hi hi 'sized shared? 'shrink shrink?
                  'fail_at start 'multiple_of divisor))
  (if end (hash-set p 'fail_through end) p))

(define (replay p blob)
  (replay-tape p (blob-choices blob)))

(define (replay-tape p tape)
  (cond [(equal? (hash-ref p 'kind) "streams") (stream-event p #f tape)]
        [(composed? p) (replay-composite p tape)]
        [else (replay-basic p tape)]))

(define (replay-basic p recorded)
  ;; Only the choices actually requested before failure must match.
  (define tape
    (case (hash-ref p 'kind)
      [("list")
       (if (= (hash-ref p 'minimum) (hash-ref p 'maximum))
           (take recorded (hash-ref p 'maximum))
           (let loop ([rest recorded] [n 0])
             ;; Forced flags consume an available slot regardless of its value.
             ;; At the cap we can also reconstruct an absent forced stop.
             (cond [(= n (hash-ref p 'maximum)) '(#f)]
                   [(null? rest) (error 'replay "missing continuation")]
                   [(or (< n (hash-ref p 'minimum)) (eq? #t (car rest)))
                    (unless (and (pair? (cdr rest)) (exact-integer? (cadr rest)))
                      (error 'replay "missing list integer"))
                    (list* #t (cadr rest) (loop (cddr rest) (add1 n)))]
                   [(eq? #f (car rest)) '(#f)]
                   [else (error 'replay "expected continuation flag")])))]
      [("dependent") (take recorded 3)]
      [("counted" "counted-sum")
       (unless (and (pair? recorded) (exact-nonnegative-integer? (car recorded))
                    (< (car recorded) (length recorded)))
         (error 'replay "invalid count or incomplete readings"))
       (take recorded (add1 (car recorded)))]
      [else (take recorded 1)]))
  (define xs (if (equal? (hash-ref p 'kind) "list")
                 (list (filter exact-integer? tape)) tape))
  (when (equal? (hash-ref p 'kind) "list")
    (unless (<= (hash-ref p 'minimum) (length (car xs)) (hash-ref p 'maximum))
      (error 'replay "list length outside bounds")))
  (define event
    (if (equal? (hash-ref p 'kind) "affine")
        (let* ([y (+ (hash-ref p 'offset) (* (car xs) (hash-ref p 'scale)))]
               [out (list y)])
          (hash 'phase "final" 'draws out 'verdict (verdict p out)
                'choice_nodes (list (int-node p (car xs)))))
        (evaluate p xs "final")))
  (for ([n (hash-ref event 'choice_nodes)])
    (define v (hash-ref n 'value))
    (define c (hash-ref n 'constraints))
    (unless (if (equal? (hash-ref n 'type) "integer")
                (and (exact-integer? v) (<= (hash-ref c 'min_value) v (hash-ref c 'max_value)))
                (boolean? v))
      (error 'replay "choice out of bounds")))
  (unless (equal? tape (map (lambda (n) (hash-ref n 'value)) (hash-ref event 'choice_nodes)))
    (error 'replay "choice shape mismatch"))
  event)

;; A failed check is still an exn:fail, with the actual choices attached.
;; Mapped outputs and child streams cannot be reconstructed from draws alone.
(struct exn:fail:property exn:fail (seed draws blob) #:transparent)

;; Decode and validate the entire recording before invoking user code.
;; Program replay accepts shorter prefixes; a saved callback should consume
;; exactly its tape, including nested streams and forced list markers.
(define (replay-property gen predicate blob)
  (define tape (blob-choices blob))
  (define event (replay-tape (hash-remove gen 'predicate) tape))
  (unless (equal? tape (nodes->choices (hash-ref event 'choice_nodes)))
    (error 'replay-property "generator did not consume the recorded choices exactly"))
  (if (and (equal? (hash-ref event 'verdict) "pass")
           (not (apply predicate (hash-ref event 'draws))))
      (hash-set event 'verdict "fail")
      event))

;; A pure predicate receives the generated arguments, spread for dependent
;; draws. Arbitrary predicates use generation only unless the program has
;; a supported shrinking order.
(define (check-property gen predicate #:seed [seed 2026] #:cases [cases 100])
  (define-values (trace result) (run (hash-set gen 'predicate predicate) seed cases))
  (when (member (hash-ref result 'status) '("health_check" "unsatisfiable"))
    (error 'property "seed ~a, generation stopped: ~s" seed result))
  (unless (equal? (hash-ref result 'status) "pass")
    (define draws (hash-ref result 'draws))
    (define blob
      (hash-ref result 'blob
                (lambda ()
                  (failure-blob (nodes->choices (hash-ref (last trace) 'choice_nodes))))))
    (raise (exn:fail:property
            (format "property: seed ~a, counterexample ~s\n  replay blob: ~a" seed draws blob)
            (current-continuation-marks) seed draws blob)))
  (unless (or (and (= (length trace) 1) (null? (hash-ref (car trace) 'choice_nodes)))
              (= cases (count (lambda (e) (equal? "pass" (hash-ref e 'verdict))) trace)))
    (error 'property "exhausted generation budget"))
  (void))
