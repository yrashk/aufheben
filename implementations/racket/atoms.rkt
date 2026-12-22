#lang racket/base
(require net/base64 racket/list "random.rkt" "engine.rkt" "constants.rkt")
(provide draw-sized)

(define (ranges chars)
  (for/fold ([rs '()]) ([c (reverse chars)])
    (define n (char->integer c))
    (if (and (pair? rs) (= (add1 n) (caar rs)))
        (cons (list n (cadar rs)) (cdr rs))
        (cons (list n n) rs))))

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
     (define all? (not (hash-has-key? p 'alphabet)))
     (define chars (sort (remove-duplicates (string->list (hash-ref p 'alphabet ""))) char<?))
     (define n (if all? (- #x110000 #x800) (length chars)))
     (define zero (count (lambda (c) (char<? c #\0)) chars))
     (define end (min (length chars) (add1 (count (lambda (c) (char<? c #\Z)) chars))))
     (define order (append (take (drop chars zero) (- end zero))
                           (reverse (take chars zero)) (drop chars end)))
     (define (at i)
       (if all?
           (integer->char (cond [(< i 43) (+ 48 i)] [(< i 91) (- 90 i)]
                                [(< i #xd800) i] [else (+ i #x800)]))
           (list-ref order i)))
     (define (simple k) (make-string k (at 0)))
     (define pool
       (append (list (simple a)) (optional (and (= a 0) (> b 0)) "")
               (optional (<= a 1 b) (simple 1)) (optional (<= a 2 b) (simple 2))
               (for/list ([s strings] #:when (and (<= a (string-length s) b)
                                                  (or all? (for/and ([c s]) (memv c chars))))) s)))
     (sample "string" (hash-set sizes 'intervals (if all? '((0 55295) (57344 1114111)) (ranges chars))) pool
             (lambda ()
               (define subset
                 (for/list ([i (add1 (index r (min n 10)))])
                   (at (cond [(<= n 256) (index r n)]
                                         [(< (unit r) 0.2) (+ 256 (index r (- n 256)))]
                                         [else (index r 256)]))))
               (list->string (for/list ([i (size)]) (pick subset)))))]))
