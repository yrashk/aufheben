#lang racket/base
(require json "wire.rkt" "hegel.rkt" "blob.rkt")
;; Tuple replay compares mapped values, including proper prefixes.
(define (numeric x) (if (boolean? x) (if x 1 0) x))
(define (product<? x y)
  (cond [(not (list? x)) (< (numeric x) (numeric y))]
        [(null? x) (pair? y)]
        [(null? y) #f]
        [(product<? (car x) (car y)) #t]
        [(product<? (car y) (car x)) #f]
        [else (product<? (cdr x) (cdr y))]))
(define (outside? p x)
  (and (hash-has-key? p 'fail_at)
       (or (product<? x (hash-ref p 'fail_at))
           (and (hash-has-key? p 'fail_through)
                (product<? (hash-ref p 'fail_through) x)))))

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
             [("tuple") (hash-set p 'predicate (lambda (x) (outside? p x)))]
             [("float")
              (hash-set p 'predicate
                        (lambda (draw)
                          ;; Compare the projected value. NaNs satisfy no ordered window.
                          (define x (floating-point-bytes->real
                                     (integer->integer-bytes (string->number (cadr draw) 16) 8 #f #t) #t))
                          (and (hash-has-key? p 'fail_at)
                               (not (<= (hash-ref p 'fail_at) x (hash-ref p 'fail_through x))))))]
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
