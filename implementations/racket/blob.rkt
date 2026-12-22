#lang racket/base
(require net/base64)
(provide failure-blob blob-choices)

;; libhegel 0.53.8 raw deterministic replay format for integer/boolean tapes.
(define (u32 x) (integer->integer-bytes x 4 #f #f))
(define (serialize x)
  (cond [(boolean? x) (bytes 1 (if x 1 0))]
        [else
         (define width (add1 (quotient (integer-length x) 8)))
         (bytes-append (bytes 0 10) (u32 width)
                       (apply bytes (for/list ([i width])
                                      (bitwise-bit-field x (* 8 i) (* 8 (add1 i))))))]))
(define (failure-blob choices)
  (define payload (apply bytes-append (bytes 0) (u32 (length choices)) (map serialize choices)))
  (bytes->string/latin-1 (base64-encode payload #"")))
(define (blob-choices blob)
  (define in (open-input-bytes (base64-decode (string->bytes/latin-1 blob))))
  (define (take n)
    (define bs (read-bytes n in))
    (unless (and (bytes? bs) (= (bytes-length bs) n)) (error 'blob "truncated"))
    bs)
  (define (count) (integer-bytes->integer (take 4) #f #f))
  (unless (eqv? 0 (read-byte in)) (error 'blob "expected raw deterministic blob"))
  (define choices
    (for/list ([i (count)])
      (case (read-byte in)
        [(1) (case (read-byte in) [(0) #f] [(1) #t] [else (error 'blob "boolean")])]
        [(0)
         (unless (eqv? 10 (read-byte in)) (error 'blob "integer subtag"))
         (define n (count))
         (unless (<= 1 n (string-length blob)) (error 'blob "invalid length"))
         (define bs (take n))
         (for/fold ([x (if (>= (bytes-ref bs (sub1 n)) 128) -1 0)])
                   ([j (in-range (sub1 n) -1 -1)])
           (+ (* x 256) (bytes-ref bs j)))]
        [else (error 'blob "unsupported choice")])))
  (unless (eof-object? (read-byte in)) (error 'blob "trailing bytes"))
  choices)
