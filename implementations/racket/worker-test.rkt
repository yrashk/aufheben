#lang racket/base
(require json racket/port racket/runtime-path)

;; The same child tape must distinguish a repaired predicate from a
;; decoder error. Drive the actual JSON lines boundary without a subprocess.
(define-runtime-path worker "worker.rkt")
(define blob "AAEAAAAFAQAAAAAKAQAAAAk=")
(define (request threshold op)
  (jsexpr->string
   (hash 'op "replay" 'blob blob
         'program (hash 'kind "streams" 'steps (list '("clone" 0) (list op 1))
                        'lo -10 'hi 10 'fail_at threshold))))
(define (total-request divisor)
  (jsexpr->string
   (hash 'op "replay" 'blob "AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="
         'program (hash 'kind "counted-sum" 'lo 0 'hi 8 'sized #t 'fail_at 7
                        'fail_through 7 'multiple_of divisor))))
(define (interval-request threshold tape)
  (jsexpr->string
   (hash 'op "replay" 'blob tape
         'program (hash 'kind "dependent" 'lo 0 'hi 4 'multiple_of 2 'fail_at threshold))))
(define interval-blob "AXicY2YAAi5GIMEMoRghFBMAAkUAKw==")
(define forced (hash 'kind "weighted" 'p 1.0))
(define ordinary (hash 'kind "integer" 'lo 1 'hi 9))
(define (forced-request parts blob)
  (jsexpr->string (hash 'op "replay" 'blob blob 'program (hash 'kind "tuple" 'parts parts))))
(define short "AAEAAAAACgEAAAAF")
(define edits
  (string-append (forced-request (list forced ordinary) "AAIAAAAACgEAAAAFAAoBAAAABg==") "\n"
                 (forced-request (list ordinary (hash-set forced 'p 0.0)) short) "\n"
                 (forced-request (list forced ordinary) short) "\n"))
(define input
  (string-append edits (request 9 "int") "\n" (request 10 "int") "\n" (request 10 "boolean") "\n"
                 (total-request 7) "\n" (total-request 2) "\n"
                 (interval-request 2 interval-blob) "\n"
                 (interval-request 3 interval-blob) "\n"
                 (interval-request 2 "AXicY2YAAi5GIMGIQjEBAAInACk=") "\n"))
(define output
  (with-output-to-string
    (lambda () (with-input-from-string input (lambda () (dynamic-require worker #f))))))
(define in (open-input-string output))
(unless (and (equal? (hash-ref (read-json in) 'blob) "AAIAAAABAQAKAQAAAAY=")
             (equal? (hash-ref (read-json in) 'blob) "AAIAAAAACgEAAAAFAQA=")
             (hash-has-key? (read-json in) 'error))
  (error 'worker "forced slot displaced an ordinary choice"))
(for ([verdict '("fail" "pass")])
  (define result (read-json in))
  (define event (hash-ref result 'event))
  (unless (and (equal? (hash-ref result 'blob) blob)
               (equal? (hash-ref event 'draws) '(9))
               (equal? (hash-ref event 'verdict) verdict))
    (error 'worker "unexpected child replay ~s" result)))
(unless (hash-has-key? (read-json in) 'error)
  (error 'worker "expected one incompatible choice error"))
(define total (read-json in))
(unless (and (equal? (hash-ref total 'blob) "AXicY2YAAi5GIMEEoZghFAsAAkgALg==")
             (equal? (hash-ref (hash-ref total 'event) 'verdict) "fail")
             (hash-has-key? (read-json in) 'error))
  (error 'worker "expected a sum of seven followed by filter rejection"))

;; The first endpoint is odd. Only the third draw satisfies the filter.
(for ([expected '("fail" "pass")])
  (define result (read-json in))
  (define event (hash-ref result 'event))
  (unless (and (equal? (hash-ref result 'blob) interval-blob)
               (equal? (hash-ref event 'draws) '(3 1 2))
               (equal? (hash-ref event 'verdict) expected))
    (error 'worker "dependent replay mismatch ~s" result)))
(unless (and (hash-has-key? (read-json in) 'error) (eof-object? (read-json in)))
  (error 'worker "stale third choice should fail"))
