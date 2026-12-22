#lang racket/base
(require json "wire.rkt" "hegel.rkt" "blob.rkt")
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
         (unless (equal? (hash-ref p 'kind) "tuple") (error 'replay "expected tuple"))
         (define event (replay (hash-set p 'predicate (lambda (_) #f)) (hash-ref input 'blob)))
         (hash 'event event 'blob (failure-blob (map (lambda (node) (hash-ref node 'value))
                                                    (hash-ref event 'choice_nodes))))]
        [else (error 'worker "unknown operation")]))
    (write-json (encode output)))
  (newline)
  (flush-output))
