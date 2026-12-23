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
(define input
  (string-append (request 9 "int") "\n" (request 10 "int") "\n" (request 10 "boolean") "\n"))
(define output
  (with-output-to-string
    (lambda () (with-input-from-string input (lambda () (dynamic-require worker #f))))))
(define in (open-input-string output))
(for ([verdict '("fail" "pass")])
  (define result (read-json in))
  (define event (hash-ref result 'event))
  (unless (and (equal? (hash-ref result 'blob) blob)
               (equal? (hash-ref event 'draws) '(9))
               (equal? (hash-ref event 'verdict) verdict))
    (error 'worker "unexpected child replay ~s" result)))
(unless (and (hash-has-key? (read-json in) 'error) (eof-object? (read-json in)))
  (error 'worker "expected one incompatible choice error"))
