#lang racket/base
(require racket/list)
(provide short-deflate)

;; RFC 1951 single-block encoding. Match miniz_oxide 0.8.9's block
;; threshold, lazy matching, leaf priority and repeat codes (LICENSE.miniz).
(define lengths '#(3 4 5 6 7 8 9 10 11 13 15 17 19 23 27 31 35 43 51 59 67 83 99 115 131 163 195 227 258))
(define distances '#(1 2 3 4 5 7 9 13 17 25 33 49 65 97 129 193 257 385 513 769 1025 1537 2049 3073 4097 6145))
(define order '(16 17 18 0 8 7 9 6 10 5 11 4 12 3 13 2 14 1 15))
(define (slot bases n)
  (for/last ([(b i) (in-indexed bases)] #:break (> b n)) i))

(define (tokens bs)
  (define n (bytes-length bs))
  (define heads (make-hasheqv))
  (define prior (make-vector n 0))
  (define (byte i) (bytes-ref bs i))
  (for ([i (in-range 1 (- n 2))])
    (define key (bitwise-and 32767 (bitwise-xor (arithmetic-shift (byte i) 10)
                                                (arithmetic-shift (byte (+ i 1)) 5)
                                                (byte (+ i 2)))))
    (vector-set! prior i (hash-ref heads key 0))
    (hash-set! heads key i))
  ;; Level six checks up to three hash-chain links per probe. A matching
  ;; two-byte suffix ends the probe even when the full match is shorter.
  (define (match-at i initial)
    (define limit (min 258 (- n i)))
    (let search ([j i] [best initial] [distance 0] [left (if (< initial 32) 43 11)])
      (cond
        [(or (zero? left) (>= best limit)) (values best distance)]
        [else
         (let probe ([p j] [links 3])
           (define next (vector-ref prior p))
           (cond
             [(zero? next) (values best distance)]
             [(and (= (byte (+ i best -1)) (byte (+ next best -1)))
                   (= (byte (+ i best)) (byte (+ next best))))
              (define k (let count ([k 0])
                          (if (and (< k limit) (= (byte (+ i k)) (byte (+ next k))))
                              (count (add1 k)) k)))
              (search next (max k best) (if (> k best) (- i next) distance) (sub1 left))]
             [(= links 1) (search next best distance (sub1 left))]
             [else (probe next (sub1 links))]))])))
  (let loop ([i 0])
    (cond [(= i n) '((256 0 0))]
          [else
           (define-values (length distance) (match-at i 2))
           (let lazy ([i i] [k length] [d distance])
             (define-values (next offset)
               (if (and (positive? d) (< k 128)) (match-at (add1 i) k) (values 0 0)))
             (cond [(positive? offset)
                    (cons (list (byte i) 0 0) (lazy (add1 i) next offset))]
                   [(zero? d) (cons (list (byte i) 0 0) (loop (add1 i)))]
                   [else (cons (list (+ 257 (slot lengths k)) k d) (loop (+ i k)))]))])))

;; The queue starts in symbol order. Stable sorting appends an internal
;; node after all existing leaves and older nodes of the same weight.
(define (widths syms minimum [limit 15])
  (define counts (make-vector (add1 (apply max (sub1 minimum) syms)) 0))
  (define result (make-vector (vector-length counts) 0))
  (for ([i syms]) (vector-set! counts i (add1 (vector-ref counts i))))
  (define leaves (for/list ([(n i) (in-indexed counts)] #:when (> n 0)) (list n i)))
  (when (= 1 (length leaves)) (vector-set! result (cadar leaves) 1))
  (let loop ([q leaves])
    (when (and (pair? q) (pair? (cdr q)))
      (define sorted (sort q < #:key car))
      (define merged (append (cdar sorted) (cdadr sorted)))
      (for ([i merged]) (vector-set! result i (add1 (vector-ref result i))))
      (loop (append (cddr sorted) (list (cons (+ (caar sorted) (caadr sorted)) merged))))))
  ;; Clamp overlong leaves and recover one slot per split. Stable weight
  ;; order gives the larger symbol the shorter code when weights tie.
  (when (for/or ([w result]) (> w limit))
    (define bins (make-vector (add1 limit) 0))
    (define occupied
      (for/sum ([w result] #:when (positive? w))
        (define k (min w limit))
        (vector-set! bins k (add1 (vector-ref bins k)))
        (arithmetic-shift 1 (- limit k))))
    (for ([_ (in-range (- occupied (arithmetic-shift 1 limit)))])
      (define k (for/first ([i (in-range (sub1 limit) 0 -1)]
                            #:when (positive? (vector-ref bins i))) i))
      (vector-set! bins limit (sub1 (vector-ref bins limit)))
      (vector-set! bins k (sub1 (vector-ref bins k)))
      (vector-set! bins (add1 k) (+ 2 (vector-ref bins (add1 k)))))
    (for ([leaf (sort leaves < #:key car)]
          [w (for*/list ([i (in-range limit 0 -1)] [_ (in-range (vector-ref bins i))]) i)])
      (vector-set! result (cadr leaf) w)))
  (vector->list result))

(define (codes ws)
  (define table (make-vector (length ws)))
  (define ordered (sort (for/list ([(w i) (in-indexed ws)] #:when (> w 0)) (cons w i))
                        < #:key car))
  (for/fold ([code 0] [prev 0]) ([x ordered])
    (define w (car x))
    (define bits (arithmetic-shift code (- w prev)))
    (define rev (for/fold ([r 0]) ([i w]) (+ (* 2 r) (if (bitwise-bit-set? bits i) 1 0))))
    (vector-set! table (cdr x) (cons rev w))
    (values (add1 bits) w))
  table)

(define (pack-widths ws)
  (define out '())
  (define (add! sym [v 0] [w 0]) (set! out (cons (list sym v w) out)))
  (let loop ([rest ws])
    (unless (null? rest)
      (define w (car rest))
      (define-values (same tail) (splitf-at rest (lambda (v) (= v w))))
      (when (> w 0) (add! w))
      (let repeat ([n (- (length same) (if (> w 0) 1 0))])
        (define k (min n (if (> w 0) 6 138)))
        (cond [(< k 3) (for ([_ k]) (add! w))]
              [else
               (cond [(> w 0) (add! 16 (- k 3) 2)]
                     [(<= k 10) (add! 17 (- k 3) 3)]
                     [else (add! 18 (- k 11) 7)])
               (repeat (- n k))]))
      (loop tail)))
  (reverse out))

(define (short-deflate bs)
  (unless (<= (bytes-length bs) 8192) (error 'short-deflate "oversize block"))
  (define bits 0)
  (define size 0)
  (define (emit v w)
    (set! bits (bitwise-ior bits (arithmetic-shift v size)))
    (set! size (+ size w)))
  (define (symbol table i)
    (define code (vector-ref table i))
    (emit (car code) (cdr code)))
  (define ts (tokens bs))
  (let ()
    (define-values (lit dist)
      (cond [(< (bytes-length bs) 48)
             (emit 3 3)
             (values (append (make-list 144 8) (make-list 112 9)
                             (make-list 24 7) (make-list 8 8))
                     (make-list 32 5))]
            [else
             (define lw (widths (map car ts) 257))
             (define dw (widths (for/list ([t ts] #:when (> (caddr t) 0))
                                  (slot distances (caddr t))) 1))
             (define packed (pack-widths (append lw dw)))
             (define ws (widths (map car packed) 19 7))
             (define table (codes ws))
             (define ordered (map (lambda (i) (list-ref ws i)) order))
             (define n (max 4 (length (dropf-right ordered zero?))))
             (emit 5 3)
             (emit (- (length lw) 257) 5)
             (emit (sub1 (length dw)) 5)
             (emit (- n 4) 4)
             (for ([w (take ordered n)]) (emit w 3))
             (for ([t packed]) (symbol table (car t)) (emit (cadr t) (caddr t)))
             (values lw dw)]))
    (define literals (codes lit))
    (define offsets (codes dist))
    (for ([t ts])
      (define v (car t))
      (symbol literals v)
      (when (> (caddr t) 0)
        (define j (- v 257))
        (define k (slot distances (caddr t)))
        (emit (- (cadr t) (vector-ref lengths j)) (if (= j 28) 0 (max 0 (sub1 (quotient j 4)))))
        (symbol offsets k)
        (emit (- (caddr t) (vector-ref distances k)) (max 0 (sub1 (quotient k 2))))))
    (apply bytes (for/list ([i (in-range 0 size 8)]) (bitwise-bit-field bits i (+ i 8))))))
