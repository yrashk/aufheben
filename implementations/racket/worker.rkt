#lang racket/base
(require json "wire.rkt" "hegel.rkt")
;; One request per line. The oracle, fixtures and comparison live outside
;; this process. Each request constructs an entirely new engine state.
(for ([line (in-lines)])
  (with-handlers ([exn:fail? (lambda (e) (write-json (hash 'error (exn-message e))))])
    (define input (decode (string->jsexpr line)))
    (define-values (trace result)
      (run (hash-ref input 'program) (hash-ref input 'seed) (hash-ref input 'budget)))
    (write-json (encode (hash 'trace trace 'result result))))
  (newline)
  (flush-output))
