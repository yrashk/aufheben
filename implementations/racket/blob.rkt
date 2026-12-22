#lang racket/base
(require net/base64 file/gzip file/gunzip)
(provide failure-blob blob-choices)

;; libhegel 0.53.8 deterministic replay format for primitive choice tapes.
(define (u32 x) (integer->integer-bytes x 4 #f #f))
(define (serialize x)
  (cond [(boolean? x) (bytes 1 (if x 1 0))]
        [(flonum? x) (bytes-append (bytes 2) (real->floating-point-bytes x 8 #f))]
        [(and (pair? x) (equal? (car x) "float"))
         (bytes-append (bytes 2) (integer->integer-bytes (cadr x) 8 #f #f))]
        [(and (pair? x) (equal? (car x) "bytes"))
         (define data (base64-decode (string->bytes/latin-1 (cadr x))))
         (bytes-append (bytes 3) (u32 (bytes-length data)) data)]
        [(string? x)
         (define out (open-output-bytes))
         (write-byte 4 out)
         (write-bytes (u32 (string-length x)) out)
         (for ([c (in-string x)]) (write-bytes (u32 (char->integer c)) out))
         (get-output-bytes out)]
        [else
         (define width (add1 (quotient (integer-length x) 8)))
         (bytes-append (bytes 0 10) (u32 width)
                       (apply bytes (for/list ([i width])
                                      (bitwise-bit-field x (* 8 i) (* 8 (add1 i))))))]))
(define max-body (arithmetic-shift 64 20))
(define (adler32 data)
  (define-values (a b)
    (for/fold ([a 1] [b 0]) ([x (in-bytes data)])
      (define next (modulo (+ a x) 65521))
      (values next (modulo (+ b next) 65521))))
  (integer->integer-bytes (+ a (* 65536 b)) 4 #f #t))

(define (failure-blob choices)
  (define body (apply bytes-append (u32 (length choices)) (map serialize choices)))
  (define packed
    (and (<= 9 (bytes-length body) max-body)
         (let ([out (open-output-bytes)])
           (deflate (open-input-bytes body) out)
           (bytes-append (bytes #x78 #x9c) (get-output-bytes out) (adler32 body)))))
  (define payload
    (if (and packed (< (bytes-length packed) (bytes-length body)))
        (bytes-append (bytes 1) packed)
        (bytes-append (bytes 0) body)))
  (bytes->string/latin-1 (base64-encode payload #"")))

(define (unpack data)
  (define end (- (bytes-length data) 4))
  (unless (and (> end 3) (= (bitwise-and (bytes-ref data 1) 15) 8)
               (< (bytes-ref data 1) 128)
               (not (bitwise-bit-set? (bytes-ref data 2) 5))
               (zero? (modulo (integer-bytes->integer data #f #t 1 3) 31)))
    (error 'blob "invalid zlib header"))
  (define in (open-input-bytes (subbytes data 3 end)))
  (define out (open-output-bytes))
  (define bounded
    (make-output-port 'choices always-evt
      (lambda (bs start stop _nonblock _break)
        (when (> (+ (file-position out) (- stop start)) max-body)
          (error 'blob "inflated body too large"))
        (write-bytes bs out start stop))
      void))
  (inflate in bounded)
  (define body (get-output-bytes out))
  (unless (and (eof-object? (read-byte in)) (bytes=? (adler32 body) (subbytes data end)))
    (error 'blob "invalid compressed payload"))
  body)

(define (blob-choices blob)
  (define encoded (base64-decode (string->bytes/latin-1 blob)))
  (unless (and (positive? (bytes-length encoded))
               (bytes=? (base64-encode encoded #"") (string->bytes/latin-1 blob)))
    (error 'blob "invalid base64"))
  (define body (case (bytes-ref encoded 0)
                 [(0) (subbytes encoded 1)]
                 [(1) (unpack encoded)]
                 [else (error 'blob "unknown envelope")]))
  (when (> (bytes-length body) max-body) (error 'blob "body too large"))
  (define in (open-input-bytes body))
  (define (remaining) (- (bytes-length body) (file-position in)))
  (define (take n)
    (when (> n (remaining)) (error 'blob "truncated"))
    (define bs (read-bytes n in))
    (unless (and (bytes? bs) (= (bytes-length bs) n)) (error 'blob "truncated"))
    bs)
  (define (count) (integer-bytes->integer (take 4) #f #f))
  (define choices
    (for/list ([i (count)])
      (case (read-byte in)
        [(1) (case (read-byte in) [(0) #f] [(1) #t] [else (error 'blob "boolean")])]
        [(2)
         (define raw (take 8))
         (define x (floating-point-bytes->real raw #f))
         (if (and (rational? x) (not (eqv? x -0.0))) x
             (list "float" (integer-bytes->integer raw #f #f)))]
        [(3) (list "bytes" (bytes->string/latin-1 (base64-encode (take (count)) #"")))]
        [(4)
         (define n (count))
         (when (> n (quotient (remaining) 4)) (error 'blob "truncated text"))
         (build-string n (lambda (_) (integer->char (count))))]
        [(0)
         (unless (eqv? 10 (read-byte in)) (error 'blob "integer subtag"))
         (define n (count))
         (unless (<= 1 n (bytes-length body)) (error 'blob "invalid length"))
         (define bs (take n))
         (for/fold ([x (if (>= (bytes-ref bs (sub1 n)) 128) -1 0)])
                   ([j (in-range (sub1 n) -1 -1)])
           (+ (* x 256) (bytes-ref bs j)))]
        [else (error 'blob "unsupported choice")])))
  (unless (eof-object? (read-byte in)) (error 'blob "trailing bytes"))
  choices)
