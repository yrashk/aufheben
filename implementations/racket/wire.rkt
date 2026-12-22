#lang racket/base
(require json racket/match racket/runtime-path)
(provide read-corpus decode encode)
(define-runtime-path default-file "../../fixtures/fixtures.json")
(define (big? x) (and (exact-integer? x) (>= (abs x) (expt 2 63))))
(define (walk f x)
  (cond [(hash? x) (for/hash ([(k v) (in-hash x)]) (values k (f v)))]
        [(list? x) (map f x)]
        [else x]))
(define (encode x) (if (big? x) (list "integer" (number->string x)) (walk encode x)))
(define (decode x)
  (match x
    [(list "integer" s)
     (define n (and (string? s) (string->number s)))
     (unless (and (big? n) (equal? (encode n) x)) (error 'decode "invalid tag ~s" x))
     n]
    [(? big?) (error 'decode "missing integer tag ~s" x)]
    [_ (walk decode x)]))
(define (read-corpus [path default-file])
  (define data (decode (call-with-input-file path read-json)))
  (unless (member (hash-ref data (quote schema)) (list 2 "oracle-values-1")) (error 'schema "unsupported corpus"))
  data)
