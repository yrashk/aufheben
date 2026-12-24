#lang racket/base
(require json "wire.rkt" "hegel.rkt" "blob.rkt")
;; Tuple replay compares mapped values, including proper prefixes.
(define (projected-float draw)
  (floating-point-bytes->real
   (integer->integer-bytes (string->number (cadr draw) 16) 8 #f #t) #t))
(define (numeric x) (if (boolean? x) (if x 1 0) x))
(define (product-order x y)
  (cond [(and (pair? x) (equal? (car x) "f64"))
         (product-order (projected-float x) y)]
        [(not (list? x))
         (define a (numeric x))
         (define b (numeric y))
         (cond [(= a b) 0] [(< a b) -1] [(> a b) 1] [else +nan.0])]
        [(null? x) (if (null? y) 0 -1)]
        [(null? y) 1]
        [else
         (define order (product-order (car x) (car y)))
         (if (zero? order) (product-order (cdr x) (cdr y)) order)]))
(define (outside? p x)
  (and (hash-has-key? p 'fail_at)
       (not (and (>= (product-order x (hash-ref p 'fail_at)) 0)
                 (or (not (hash-has-key? p 'fail_through))
                     (<= (product-order x (hash-ref p 'fail_through)) 0))))))

;; One request per line. The oracle, fixtures and comparison live outside
;; this process. Each request constructs an entirely new engine state.
(for ([line (in-lines)])
  (with-handlers ([exn:fail? (lambda (e) (write-json (hash 'error (exn-message e))))])
    (define input (decode (parse-wire line)))
    (define p (hash-ref input 'program))
    (define output
      (case (hash-ref input 'op "run")
        [("run")
         (define-values (trace result)
           (run p (hash-ref input 'seed) (hash-ref input 'budget)))
         (hash 'trace trace 'result result)]
        [("replay")
         (define spec
           (case (hash-ref p 'kind)
             [("tuple" "float") (hash-set p 'predicate (lambda (x) (outside? p x)))]
             [("tree" "ipv4" "ipv6" "uuid" "binary" "text" "characters") (hash-set p 'predicate (lambda (_) #f))]
             [("list" "integer" "affine" "dependent" "streams" "counted" "counted-sum") p]
             [else (error 'replay "unsupported replay program")]))
         (define event (replay spec (hash-ref input 'blob)))
         (define passing-replay?
           (and (member (hash-ref p 'kind) '("float" "tuple" "list" "integer" "affine" "dependent" "streams" "counted" "counted-sum")) (hash-has-key? p 'fail_at)
                (equal? (hash-ref event 'verdict) "pass")))
         (define observed-rejection?
           (and (eq? #t (hash-ref input 'observe_rejection #f))
                (equal? "reject" (hash-ref event 'verdict))))
         (unless (or observed-rejection? passing-replay? (equal? "fail" (hash-ref event 'verdict)))
           (error 'replay "failure did not reproduce"))
         (hash 'event event 'blob (failure-blob (nodes->choices (hash-ref event 'choice_nodes))))]
        [else (error 'worker "unknown operation")]))
    (write-json (encode output)))
  (newline)
  (flush-output))
