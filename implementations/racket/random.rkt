#lang racket/base
(require racket/list racket/math)
(provide seeded spawn parameters integer-draw coin index unit)

;; SplitMix64 seeding and xoshiro256++ on 64-bit targets.
(define (word x) (bitwise-and x #xffffffffffffffff))
(define (rotate x n)
  (word (bitwise-ior (arithmetic-shift x n) (arithmetic-shift x (- n 64)))))
(define (stream a b c d)
  (lambda ()
    (define out (word (+ a (rotate (word (+ a d)) 23))))
    (define t (word (arithmetic-shift b 17)))
    (set! c (bitwise-xor c a))
    (set! d (bitwise-xor d b))
    (set! b (bitwise-xor b c))
    (set! a (bitwise-xor a d))
    (set! c (bitwise-xor c t))
    (set! d (rotate d 45))
    out))
(define (seeded seed)
  (define (mix z n) (bitwise-xor z (arithmetic-shift z (- n))))
  (apply stream
         (for/list ([i (in-range 1 5)])
           (define x (word (+ seed (* i #x9e3779b97f4a7c15))))
           (define y (word (* (mix x 30) #xbf58476d1ce4e5b9)))
           (mix (word (* (mix y 27) #x94d049bb133111eb)) 31))))
(define (spawn r) (stream (r) (r) (r) (r)))
(define (unit r) (/ (arithmetic-shift (r) -11) 9007199254740992.0))
(define (index r n)
  (define base (arithmetic-shift 1 32))
  (define (product) (* n (arithmetic-shift (r) -32)))
  (define-values (hi lo) (quotient/remainder (product) base))
  (if (> lo (- base n))
      (+ hi (quotient (+ lo (quotient (product) base)) base))
      hi))
(define (coin r p) (>= (bitwise-and (r) 255) (max 1 (min 255 (floor (* 256 (- 1 p)))))))

;; Marsaglia-Tsang gamma samples for per-case Dirichlet weights.
(define (gamma r a)
  (cond [(< a 1) (* (gamma r (+ a 1)) (expt (unit r) (/ 1.0 a)))]
        [else
         (define d (- a (/ 1.0 3)))
         (define c (/ 1.0 (sqrt (* 9 d))))
         (let loop ()
           (define x (* (sqrt (* -2.0 (log (- 1.0 (unit r))))) (cos (* 2 pi (unit r)))))
           (define t (+ 1.0 (* c x)))
           (define v (* t t t))
           (cond [(<= v 0) (loop)]
                 [else
                  (define u (unit r))
                  (if (or (< u (- 1.0 (* 0.0331 x x x x)))
                          (< (log u) (+ (* 0.5 x x) (* d (+ (- 1 v) (log v))))))
                      (* d v) (loop))]))]))
(define (parameters r [floats? #f])
  (define weights (for/list ([a '(0.08 0.8 0.12 2.2)]) (gamma r a)))
  ;; Even integer-only cases draw the float parameters.
  (define floats (for/list ([i (in-range 17)]) (gamma r (cond [(= i 16) 4.0] [(<= 9 i 13) 0.125] [else 0.25]))))
  (define (normalize xs)
    (define sum (apply + xs))
    (map (lambda (w) (/ w sum)) xs))
  (case floats?
    [(both) (values (normalize weights) (normalize floats))]
    [else (normalize (if floats? floats weights))]))

(define (sorted xs) (sort (remove-duplicates xs) <))
(define (signed xs) (append xs (map - xs)))
(define interesting
  (sorted (append (signed (append (range 9)
                                  (for*/list ([i (in-range 4 14)] [j '(-1 0)]) (+ (expt 2 i) j))))
                  (append-map (lambda (i) (list (- (expt 2 i)) (sub1 (expt 2 i)))) '(15 31 63)))))
(define diffuse
  (sorted
   (signed
    (for*/list ([n (append (for/list ([i (in-range 16 66)]) (expt 2 i))
                           (for/list ([i (in-range 5 20)]) (expt 10 i))
                           (for/list ([i (in-range 9 21)]) (apply * (range 1 (add1 i))))
                           '(510510 6469693230 304250263527210 32589158477190044730))]
                [delta '(-1 0 1)]) (+ n delta)))))
;; Racket's (log x 2) divides two logarithms and can return
;; 62.00000000000001 for 2^62. Extract the binary exponent first.
(define (log2-positive x)
  (define exponent (sub1 (integer-length (exact-floor x))))
  (+ exponent (log (/ x (expt 2.0 exponent)) 2)))
(define (outer x)
  (define z (/ (log2-positive (+ 1.0 (abs x))) 13.0))
  (+ 0.5 (* (if (< x 0) -0.5 0.5) (/ z (sqrt (+ 2 (* z z)))))))
(define left (outer -256))
(define right (outer 256))
(define density
  (/ (* 0.35355339059327423 (expt (+ 1.0 (/ (sqr (/ (log 257.0 2) 13)) 2)) -1.5))
     (* 13 257 (log 2))))
(define alpha (/ 1.0 (+ (* 512 density) (- 1.0 (- right left)))))
(define beta (* alpha density 512))
(define edge (* alpha left))
(define (cdf x)
  (cond [(< x -256) (* alpha (outer x))]
        [(<= x 256) (+ edge (* beta (/ (+ x 256.0) 512)))]
        [else (+ edge beta (* alpha (- (outer x) right)))]))
(define (inverse u)
  (cond [(< edge u (+ edge beta)) (+ -256.0 (* 512 (/ (- u edge) beta)))]
        [else
         (define p (if (<= u edge) (/ u alpha) (+ right (/ (- u edge beta) alpha))))
         (define y (* 13.0 (/ (- (* 2 p) 1) (sqrt (* 2 p (- 1 p))))))
         (* (sgn y) (expm1-tail (* (abs y) (log 2))))]))
(define (uniform128 r n)
  ;; rand's i128 range sampler consumes the low word first.
  (define base (arithmetic-shift 1 128))
  (define (product) (* n (+ (r) (arithmetic-shift (r) 64))))
  (define-values (hi lo) (quotient/remainder (product) base))
  (if (> lo (- base n))
      (+ hi (quotient (+ lo (quotient (product) base)) base))
      hi))

;; When either endpoint exceeds signed i128, draw a bit width first,
;; then fill the remaining bits with masked, little-endian random bytes.
(define (large-middle r lo hi)
  (define center (max lo (min hi 0)))
  (define below (- center lo))
  (define above (- hi center))
  (define span (max below above))
  (define a (cdf -0.5))
  (define b (cdf (+ (min span 1.7976931348623157e308) 0.5)))
  (define sample (round-away (inverse (+ a (* (unit r) (- b a))))))
  (define width (min (integer-length span) (integer-length sample)))
  (define magnitude
    (cond [(zero? width) 0]
          [else
           (define base (arithmetic-shift 1 (sub1 width)))
           (define room (min (sub1 base) (- span base)))
           (define bits (integer-length room))
           (let retry ()
             (define n
               (bitwise-bit-field
                (for/sum ([i (in-range 0 bits 8)])
                  (arithmetic-shift (bitwise-bit-field (r) 32 40) i))
                0 bits))
             (if (> n room) (retry) (+ base n)))]))
  (if (and (<= magnitude below) (or (> magnitude above) (bitwise-bit-set? (r) 63)))
      (- center magnitude) (+ center magnitude)))

(define (integer-draw r params lo hi)
  (define (within xs) (filter (lambda (x) (<= lo x hi)) xs))
  (define (pick xs) (list-ref xs (index r (length xs))))
  (define (middle)
    (define a (cdf (- lo 0.5)))
    (define b (cdf (+ hi 0.5)))
    (if (< (- b a) 1e-13)
        (+ lo (uniform128 r (add1 (- hi lo))))
        (max lo (min hi (round-away (inverse (+ a (* (unit r) (- b a)))))))))
  (cond [(= lo hi) lo]
        [(or (< lo (- (expt 2 127))) (>= hi (expt 2 127)))
         (define u (unit r))
         (define end (car params))
         (define special (+ end (cadr params)))
         (define other (+ special (caddr params)))
         (define (powers)
           (for*/list ([i (in-range 1 (add1 (min 128 (integer-length (- hi lo)))))]
                       [sign '(-1 1)]
                       #:do [(define x (* sign (expt 2 i)))]
                       #:when (<= lo x hi)) x))
         (cond [(< u end) (pick (remove-duplicates (list lo hi (add1 lo) (sub1 hi))))]
               [(and (< u special) (pair? (within interesting))) (pick (within interesting))]
               [(and (< u other) (pair? (powers))) (pick (sort (powers) <))]
               [else (large-middle r lo hi)])]
        [(< (- hi lo) 256)
         (define pool (sorted (list* lo hi (within (append interesting diffuse)))))
         (if (< (unit r) (min 0.5 (* 0.01 (length pool)))) (pick pool) (middle))]
        [else
         (define u (unit r))
         (define end (car params))
         (define special (+ end (cadr params)))
         (define other (+ special (caddr params)))
         (cond [(< u end) (pick (list lo hi (add1 lo) (sub1 hi)))]
               [(and (< u special) (pair? (within interesting))) (pick (within interesting))]
               [(and (< u other) (pair? (within diffuse))) (pick (within diffuse))]
               [else (middle)])]))

;; SunPro expm1 reduction for positive log-tail samples (see LICENSE.expm1).
(define (expm1-tail v)
  (define k (exact-round (* v 1.4426950408889634)))
  (define hi (- v (* k 0.6931471803691238)))
  (define lo (* k 1.9082149292705877e-10))
  (define x (- hi lo))
  (define c (- hi x lo))
  (define h (* 0.5 x x))
  (define poly
    (for/fold ([q 0.0]) ([a '(-2.0109921818362437e-7 4.008217827329362e-6
                               -7.936507578674879e-5 0.0015873015872548146
                               -0.03333333333333313 1.0)])
      (+ a (* h q))))
  (define t (- 3.0 (* poly 0.5 x)))
  (define e (- (* x (- (* h (/ (- poly t) (- 6.0 (* x t)))) c)) c h))
  (define scale (expt 2.0 k))
  (cond [(> k 56) (- (* (+ (- x e) 1.0) scale) 1.0)]
        [(< k 20) (* (+ (- x e) (- 1.0 (/ 1.0 scale))) scale)]
        [else (* (+ (- x (+ e (/ 1.0 scale))) 1.0) scale)]))
(define (round-away x)
  (define n (exact-truncate x))
  (if (>= (abs (- x n)) 0.5) (+ n (if (< x 0) -1 1)) n))
