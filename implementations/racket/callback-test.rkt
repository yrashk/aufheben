#lang racket/base
(require racket/list "hegel.rkt" "blob.rkt")

;; Save a real failure. Replaying with the repaired predicate must visit
;; exactly the same choices once, without running a search.
(define (round-trip gen predicate expected [seed 42])
  (define failure
    (with-handlers ([exn:fail:property? values])
      (check-property gen predicate #:seed seed #:cases 64)
      (error 'callback "expected a counterexample")))
  (define saved (exn:fail:property-blob failure))
  (define draws (exn:fail:property-draws failure))
  (define event (replay-property gen predicate saved))
  (define seen '())
  (define fixed
    (replay-property gen (lambda xs (set! seen (cons xs seen)) #t) saved))
  (unless (and (exn:fail? failure)
               (= seed (exn:fail:property-seed failure))
               (equal? expected draws)
               (equal? seen (list expected))
               (equal? (hash-ref event 'draws) expected)
               (equal? (hash-ref event 'verdict) "fail")
               (equal? (hash-ref event 'phase) "final")
               (equal? fixed (hash-set event 'verdict "pass"))
               (equal? saved (failure-blob (nodes->choices (hash-ref event 'choice_nodes)))))
    (error 'callback "unexpected replay ~s" event))
  saved)

(define clock
  (round-trip (integers -48 48) (lambda (n) (<= 0 (remainder n 24) 23)) '(-1)))
(unless (equal? clock "AAEAAAAACgEAAAD/")
  (error 'clock "changed clock recording"))
(define trip
  (round-trip (dependent -20 20)
              (lambda (a b stop) (= (- b a) (+ (abs (- stop a)) (abs (- b stop)))))
              '(12 -2 0)))
(unless (equal? (blob-choices trip) '(12 -2 0))
  (error 'trip "expected all three dependent choices"))

;; The source value 3 maps to 13. The blob must store 3 even after shrinking.
(define mapped
  (round-trip (affine (integers 0 100) 4 1) (lambda (x) (< x 13)) '(13)))
(unless (equal? (blob-choices mapped) '(3)) (error 'mapped "lost source choice"))

(define cloned
  (round-trip (cloned-draws (integers 0 100) '((clone 0) (int 1)) #:shrink? #t)
              (lambda (n) (< n 4)) '(4)))
(unless (equal? (blob-choices cloned) (list (clone-record '(4))))
  (error 'clone "lost child tape"))

;; A generated composite can have more callback values than primitive choices.
(define packet
  (round-trip (tuple (constant 'ok) (sampled '(red blue)) (integers 4 7))
              (lambda (_) #f) '((ok red 4))))
(unless (equal? (blob-choices packet) '(0 4)) (error 'packet "lost sample index"))

;; Even a single required reading needs its two continuation markers.
(define series
  (round-trip (lists (integers 8 8) 1 4) (lambda (_) #f) '((8))))
(unless (equal? (blob-choices series) '(#t 8 #f)) (error 'series "lost list markers"))

;; User exceptions are not counterexamples.
(define bug (exn:fail "predicate error" (current-continuation-marks)))
(unless (with-handlers ([exn:fail? (lambda (e) (eq? e bug))])
          (check-property (booleans) (lambda (_) (raise bug)))
          #f)
  (error 'callback "lost predicate exception"))

(define bad-input-calls 0)
(for ([bad (list "!" (failure-blob '()) (failure-blob '(#f)) (failure-blob '(49))
                 (failure-blob '(1 2)))])
  (unless (with-handlers ([exn:fail? (lambda (e) (not (exn:fail:property? e)))])
            (replay-property (integers -48 48)
                             (lambda (_) (set! bad-input-calls (add1 bad-input-calls)) #t)
                             bad)
            #f)
    (error 'callback "accepted invalid recording ~s" bad)))
(unless (zero? bad-input-calls) (error 'callback "called predicate on invalid input"))

;; Vary the mapped output without changing the forced integer tape.
(unless (void?
         (check-property
          (integers 1 100)
          (lambda (offset)
            (define saved
              (round-trip (affine (integers 3 3) 2 offset) (lambda (_) #f)
                          (list (+ 6 offset)) offset))
            (equal? (blob-choices saved) '(3)))
          #:seed 42 #:cases 16))
  (error 'callback "successful check must return void"))
;; The saved pair has opposite overflow magnitudes, not literal zeros.
(define zeros (tuple (floats #:width 32 #:min -0.0)
                     (floats #:width 32 #:max -0.0) (booleans)))
(define overflow "AAMAAAACAAAAAAAA8EcC/////////8cBAQ==")
(define (both-negative? xs) (equal? xs '(-0.0 -0.0 #t)))
(define projected (replay-property zeros both-negative? overflow))
(define changed (replay-property zeros (lambda (xs) (not (both-negative? xs))) overflow))
(unless (and (equal? (hash-ref projected 'verdict) "pass")
             (equal? changed (hash-set projected 'verdict "fail"))
             (equal? overflow (failure-blob (nodes->choices (hash-ref projected 'choice_nodes)))))
  (error 'float "signed projection or raw choices changed ~s" projected))
;; Tightening either endpoint rejects before the callback. Restoring
;; both bounds must allow the original signed pair again.
(define crossed "AAMAAAACAAAAAAAAAIACAAAAAAAAAAABAQ==")
(define (bounded-pair a b)
  (tuple (floats #:width 32 #:min a) (floats #:width 32 #:max b) (booleans)))
(for ([gen (list (bounded-pair 0.0 0.0) (bounded-pair -0.0 -0.0))])
  (define calls 0)
  (define (accept xs)
    (set! calls (add1 calls))
    (equal? xs '(-0.0 0.0 #t)))
  (define rejected?
    (with-handlers ([exn:fail? (lambda (_) #t)])
      (replay-property gen accept crossed)
      #f))
  (unless (and rejected? (zero? calls)
               (equal? (hash-ref (replay-property (bounded-pair -0.0 0.0) accept crossed)
                                 'verdict) "pass")
               (= calls 1))
    (error 'float "wrong admission or retry")))
(for ([bad (list (lambda () (floats #:width 16))
                 (lambda () (floats #:min 0.0 #:max -0.0))
                 (lambda () (floats #:min +nan.0))
                 (lambda () (floats #:width 32 #:max 0.1)))])
  (when (with-handlers ([exn:fail? (lambda (_) #f)]) (bad))
    (error 'float "accepted invalid generator")))
(check-property (floats #:width 32 #:min -1 #:max 1)
                (lambda (v) (and (flonum? v) (<= -1 v 1))) #:seed 42 #:cases 64)
(void (round-trip (floats #:min 0.0 #:max 0.0) (lambda (_) #f) '(0.0)))
(displayln "Callback replay passed")
