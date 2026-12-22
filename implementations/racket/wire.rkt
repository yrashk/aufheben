#lang racket/base
(require json racket/port racket/match racket/runtime-path)
(provide parse-wire read-corpus decode encode)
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
  (define data (decode (parse-wire (call-with-input-file path port->string))))
  (unless (member (hash-ref data (quote schema)) (list 2 "oracle-values-1")) (error 'schema "unsupported corpus"))
  data)
;; The json reader builds a decimal's exact significand first, erasing
;; the sign of -0.0. Its underflow path preserves the sign. Tokenize whole
;; numbers and quoted strings so neither text nor -0.01 can be rewritten.
(define tokens #px"\"(?:[^\"\\\\]|\\\\.)*\"|-?[0-9]+(?:\\.[0-9]+)?(?:[eE][+-]?[0-9]+)?")
(define (parse-wire str)
  (string->jsexpr
   (if (regexp-match? #rx"-0" str)
       (regexp-replace* tokens str
         (lambda (s)
           (if (regexp-match? #px"^-0(?:\\.0+(?:[eE][+-]?[0-9]+)?|[eE][+-]?[0-9]+)$" s)
               "-1e-401" s)))
       str)))
