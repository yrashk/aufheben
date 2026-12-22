#lang racket/base
(require net/base64 racket/list "random.rkt" "engine.rkt" "constants.rkt")
(provide draw-sized character-ranges)

(define (ranges chars)
  (for/fold ([rs '()]) ([c (reverse chars)])
    (define n (char->integer c))
    (if (and (pair? rs) (= (add1 n) (caar rs)))
        (cons (list n (cadar rs)) (cdr rs))
        (cons (list n n) rs))))

;; The codec limits the full domain, including explicitly added scalars.
;; Keep the intervals compact even for unrestricted UTF-8.
(define (character-ranges p)
  (define limit
    (case (hash-ref p 'codec)
      [("ascii") 127] [("latin-1" "iso-8859-1") 255] [("utf-8") #x10ffff]
      [else (error 'characters "unknown codec")]))
  (define low (hash-ref p 'min_codepoint))
  (define high (min limit (hash-ref p 'max_codepoint)))
  (define added (map char->integer (string->list (hash-ref p 'include_characters))))
  (define removed (sort (map char->integer (string->list (hash-ref p 'exclude_characters))) <))
  (define pieces
    (for/list ([x added])
      (when (or (> x limit) (memv x removed)) (error 'characters "conflicting character filters"))
      (list x x)))
  (define (split a b)
    (for ([x removed] #:when (<= a x b))
      (when (< a x) (set! pieces (cons (list a (sub1 x)) pieces)))
      (set! a (add1 x)))
    (when (<= a b) (set! pieces (cons (list a b) pieces))))
  (split low (min high #xd7ff))
  (split (max low #xe000) high)
  (reverse
   (for/fold ([out '()]) ([span (sort pieces < #:key car)])
     (if (and (pair? out) (<= (car span) (add1 (cadar out))))
         (cons (list (caar out) (max (cadar out) (cadr span))) (cdr out))
         (cons span out)))))

(define (span-size span) (- (add1 (cadr span)) (car span)))

(define (draw-sized p r choose)
  (define a (hash-ref p 'minimum))
  (define b (hash-ref p 'maximum))
  (define sizes (hash 'min_size a 'max_size b))
  (define (size)
    (if (= a b) a
        (let ([u (unit r)])
          (if (zero? u) b
              (min b (+ a (inexact->exact (floor (/ (log u) (log (probability p)))))))))))
  (define (pick xs) (list-ref xs (index r (length xs))))
  (define (sample type constraints pool random)
    (choose (lambda ()
              (cond [(not r) (car pool)]
                    [(< (unit r) (min 0.5 (* 0.01 (length pool)))) (pick pool)]
                    [else (random)]))
            (lambda (v) (hash 'type type 'constraints constraints 'value v 'was_forced #f))))
  (define (optional yes x) (if yes (list x) '()))
  (case (hash-ref p 'kind)
    [("binary")
     (define (tag bs) (list "bytes" (bytes->string/utf-8 (base64-encode bs #""))))
     (sample "bytes" sizes
             (map tag (append (list (make-bytes a)) (optional (and (= a 0) (> b 0)) (bytes 0))
                              (optional (<= a 1 b) (bytes 255))))
             (lambda ()
               (tag (list->bytes (for/list ([i (size)]) (bitwise-bit-field (r) 32 40))))))]
    [("text")
     (define spans
       (cond [(hash-has-key? p 'intervals) (hash-ref p 'intervals)]
             [(hash-has-key? p 'alphabet)
              (ranges (sort (remove-duplicates (string->list (hash-ref p 'alphabet))) char<?))]
             [else '((0 55295) (57344 1114111))]))
     (define n (for/sum ([span spans]) (span-size span)))
     (when (zero? n) (error 'characters "empty alphabet"))
     (define (below x)
       (for/sum ([span spans]) (max 0 (- (min x (add1 (cadr span))) (car span)))))
     (define zero (below 48))
     (define end (min n (add1 (below 90))))
     (define (at i)
       (define pos (cond [(< i (- end zero)) (+ i zero)]
                         [(< i end) (- end 1 i)]
                         [else i]))
       (let locate ([rest spans] [j pos])
         (define width (span-size (car rest)))
         (if (< j width) (integer->char (+ (caar rest) j))
             (locate (cdr rest) (- j width)))))
     (define (allowed? c)
       (for/or ([span spans]) (<= (car span) (char->integer c) (cadr span))))
     (define (simple k) (make-string k (at 0)))
     (define pool
       (append (list (simple a)) (optional (and (= a 0) (> b 0)) "")
               (optional (<= a 1 b) (simple 1)) (optional (<= a 2 b) (simple 2))
               (for/list ([s strings] #:when (and (<= a (string-length s) b)
                                                  (for/and ([c s]) (allowed? c)))) s)))
     (sample "string" (hash-set sizes 'intervals spans) pool
             (lambda ()
               (define subset
                 (for/list ([i (add1 (index r (min n 10)))])
                   (at (cond [(<= n 256) (index r n)]
                                         [(< (unit r) 0.2) (+ 256 (index r (- n 256)))]
                                         [else (index r 256)]))))
               (list->string (for/list ([i (size)]) (pick subset)))))]))
