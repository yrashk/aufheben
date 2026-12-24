#lang racket/base
(require racket/list racket/math racket/format "random.rkt")
(provide draw-float floats)

;; Preserve the raw binary64 choice independently of width conversion.
(define (bits x [size 8])
  (integer-bytes->integer (real->floating-point-bytes x size #t) #f #t))
(define (real-of n [size 8])
  (floating-point-bytes->real (integer->integer-bytes n size #f #t) #t))
(define (wire x) (if (and (rational? x) (not (eqv? x -0.0))) x (list "float" (bits x))))
(define (pow n) (arithmetic-shift 1 n))
(define mask (sub1 (pow 52)))
(define max64 (real-of #x7fefffffffffffff))
(define max32 (real-of #x7f7fffff 4))
(define (below x) (real-of (sub1 (bits x))))
;; Only the public constructor opts into native callback values. JSON
;; programs retain tagged binary64 words, including signaling NaNs.
(define native-key (gensym 'flonum))
(define (floats #:width [width 64] #:min [lo -inf.0] #:max [hi +inf.0])
  (unless (memv width '(32 64))
    (raise-argument-error 'floats "32 or 64" width))
  (define (bound x)
    (unless (and (real? x) (not (nan? x)))
      (raise-argument-error 'floats "non-NaN real bound" x))
    (define size (if (= width 32) 4 8))
    (define y (real-of (bits x size) size))
    (unless (= x y)
      (error 'floats "bound ~s is not exactly representable at width ~a" x width))
    y)
  (define a (bound lo))
  (define b (bound hi))
  (when (or (> a b) (and (eqv? a 0.0) (eqv? b -0.0)))
    (error 'floats "empty float interval"))
  (hash 'kind "float" 'width width 'lo a 'hi b native-key #t))

(define (draw-float p r weights choose)
  (define narrow? (= (hash-ref p 'width) 32))
  (define size (if narrow? 4 8))
  (define e (if narrow? 127 1023))
  (define m (if narrow? 23 52))
  (define largest (if narrow? max32 max64))
  (define (power n) (exact->inexact (expt 2 n)))
  (define normal (power (- 1 e)))
  (define tiny (power (- 1 e m)))
  ;; Open endpoints step over both zeros, unlike the endpoint pool.
  (define (next-up x)
    (if (zero? x) tiny (real-of (+ (bits x size) (if (negative? x) -1 1)) size)))
  (define a (exact->inexact (hash-ref p 'lo -inf.0)))
  (define b (exact->inexact (hash-ref p 'hi +inf.0)))
  (when (and narrow? (or (not (= a (real-of (bits a 4) 4)))
                         (not (= b (real-of (bits b 4) 4)))))
    (error 'floats "inexact binary32 endpoint"))
  (define low (if (hash-ref p 'lo_open #f) (next-up a) a))
  (define high (if (hash-ref p 'hi_open #f) (- (next-up (- b))) b))
  (define open? (and (infinite? low) (infinite? high)))
  (define snm (if (and (< low normal) (> high (- normal))) tiny normal))
  ;; Clear low fraction bits while staying in the highest eligible exponent.
  (define (simplest-positive a b)
    (if (<= (ceiling a) b)
        (ceiling a)
        (let loop ([h (bits b)])
          (define next (bitwise-and h (sub1 h)))
          (if (or (zero? (bitwise-and h mask)) (< next (bits a)))
              (real-of h)
              (loop next)))))
  (when (and (eqv? low 0.0) (eqv? high -0.0)) (error 'float "empty interval"))
  (define simplest (cond [(zero? high) high] [(positive? low) (simplest-positive low high)]
                         [(negative? high) (- (simplest-positive (- high) (- low)))]
                         [else 0.0]))
  (define constraints
    (hash 'min_value (wire low) 'max_value (wire high) 'allow_nan open?
          'allow_infinity (or (infinite? low) (infinite? high)) 'smallest_nonzero_magnitude snm))
  (define (valid? x)
    (or (and (nan? x) open?)
        (and (<= low x high) (not (and (eqv? low 0.0) (eqv? x -0.0)))
             (not (and (eqv? high -0.0) (eqv? x 0.0)))
             (or (zero? x) (>= (abs x) snm)))))
  (define (flip) (bitwise-bit-set? (r) 63))
  (define (between a b)
    (define n (add1 (- b a)))
    (define product (* n (r)))
    (define rem (bitwise-bit-field product 0 64))
    (+ a (arithmetic-shift product -64)
       (if (and (> rem (- (pow 64) n))
                (>= (+ rem (arithmetic-shift (* n (r)) -64)) (pow 64))) 1 0)))
  (define (pick . candidates)
    (define xs (remove-duplicates (filter valid? candidates)))
    (and (pair? xs) (list-ref xs (index r (length xs)))))
  (define (either f)
    (define first (flip))
    (or (f first) (f (not first))))
  (define (signed f)
    (either (lambda (neg?)
              (define a (max snm (if neg? (- high) low)))
              (define b (min max64 (if neg? (- low) high)))
              (define v (and (<= a b) (f a b)))
              (and v (if neg? (- v) v)))))
  (define (band start end)
    (signed
     (lambda (a b)
       (define l (bits (max a start)))
       (define h (bits (min b end)))
       (and (<= l h)
            (let ([base (* (pow 52) (between (quotient l (pow 52)) (quotient h (pow 52))))])
              (real-of (between (max l base) (min h (+ base mask)))))))))
  (define (integer-sample half?)
    (signed
     (lambda (a b)
       (define shift (if half? 0.5 0.0))
       (define l (max (if half? 0 1) (exact-ceiling (- a shift))))
       (define h (min (if half? (sub1 (pow m)) (pow (add1 m))) (exact-floor (- b shift))))
       (and (<= l h)
            (let* ([k (integer-length l)]
                   [width (+ k (index r (add1 (- (integer-length h) k))))])
              (+ shift (between (max l (pow (sub1 width))) (min h (sub1 (pow width))))))))))
  (define (edge near-one?)
    (signed
     (lambda (a b)
       (define l (bits a size))
       (define h (min (bits largest size) (bits b size)))
       (define (sample x y)
         (and (<= (max x l) (min y h))
              (real-of (between (max x l) (min y h)) size)))
       (cond [near-one?
              (define span (pow (- m 1 (index r m))))
              (define one (bits 1.0 size))
              (either (lambda (lower?)
                        (if lower? (sample (- one (sub1 (* 2 span))) (sub1 one))
                            (sample one (+ one span -1)))))]
             [else
              (define first (max 1 (ceiling (/ l (pow m)))))
              (define last (quotient h (pow m)))
              (and (<= first last)
                   (let ([v (* (pow m) (between first last))])
                     (real-of (if (and (flip) (> v l)) (sub1 v) v) size)))]))))
  (define (non-dyadic)
    (define (odd-denom) (add1 (* 2 (between 1 500))))
    (define decimal? (flip))
    (define q (if decimal? (expt 10 (add1 (index r 8))) (odd-denom)))
    (define n (between 1 (if decimal? (* 100 q) 300)))
    (define v (exact->inexact (/ (if (zero? (modulo n (if decimal? 5 q))) (add1 n) n) q)))
    (or (either (lambda (neg?) (define x (if neg? (- v) v)) (and (valid? x) x)))
        (and (rational? (- high low))
             (let ([d (odd-denom)]) (+ low (* (- high low) (/ (between 1 (sub1 d)) (exact->inexact d))))))))
  (define (next x)
    (cond [(and (not narrow?) (eqv? x -0.0)) 0.0]
          [(zero? x) tiny]
          [else (real-of (+ (bits x size) (if (negative? x) -1 1)) size)]))
  (define (category)
    (define u (unit r))
    (for/fold ([acc 0.0] [i 0] #:result i)
              ([w weights] #:break (< u acc))
      (values (+ acc w) (add1 i))))
  (define (sample)
    (define v
      (case (category)
        [(1) (pick low high (next low) (+ low 1.0) (- high 1.0) (- (next (- high))))]
        [(2) (band normal (below 0.1))]
        [(3) (band tiny (- normal tiny))]
        [(4) (edge #t)]
        [(5) (integer-sample #f)]
        [(6) (integer-sample #t)]
        [(7) (band (power e) largest)]
        [(8) (define k (/ (add1 e) 2)) (band (power (sub1 k)) (below (power (add1 k))))]
        [(9) (define k (/ (- 1 e) 2)) (band (power (- k 2)) (below (power (add1 k))))]
        [(10) (and open? (real-of (+ (if (flip) (pow 63) 0) #x7ff0000000000000
                                     (if (flip) (pow 51) (between 1 mask)))))]
        [(11) (pick +inf.0 -inf.0)]
        [(12) (pick largest (- largest))]
        [(13) (define limit (power (add1 m))) (pick limit (- limit))]
        [(14) (pick 0.0 -0.0)]
        [(15) (edge #f)]
        [(16) (non-dyadic)]
        [else #f]))
    (or (and v (valid? v) v)
        (and (flip) (band snm max64))
        (let* ([u (unit r)]
               [x (+ (* (max low (- max64)) (- 1.0 u)) (* (min high max64) u))])
          (if (valid? x) x simplest))))
  (define raw
    (choose (lambda () (wire (if r (sample) simplest)))
            (lambda (v) (hash 'type "float" 'constraints constraints 'value v 'was_forced #f))))
  (define result
    (cond [(list? raw) (cadr raw)]
          [(not narrow?) (bits raw)]
          [else
           (define y (real-of (bits raw 4) 4))
           (if (rational? y) (bits y)
               (let* ([a (max low (- max32))] [b (min high max32)]
                      [fraction (/ (bitwise-and (bits raw) mask) (exact->inexact mask))]
                      [v (+ a (* (- b a) fraction))]
                      ;; Cancellation can give +0.0 at a -0.0 endpoint.
                      ;; On equality keep the endpoint's sign.
                      [bounded (cond [(>= v b) b] [(<= v a) a] [else v])])
                 (bits (real-of (bits bounded 4) 4))))]))
  (if (hash-ref p native-key #f)
      (real-of result)
      (list "f64" (~r result #:base 16 #:min-width 16 #:pad-string "0"))))
