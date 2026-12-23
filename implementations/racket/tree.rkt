#lang racket/base
(require "engine.rkt")
(provide draw-tree)

;; Binary branches always close with exactly two children, so the
;; arity estimate stays at its prior of 2 throughout retries.
(define grow 0.95)
(define (profile target tail depth)
  (define (level x) (+ (- 1.0 grow) (* grow 2.0 x)))
  (let loop ([k 0] [lo (/ (- 1.0 tail) (- 1.0 (* 2.0 tail)))])
    (define hi (level lo))
    (cond [(= depth 0) (values 0 tail 1.0)]
          [(and (< hi target) (< k (min depth 4096))) (loop (add1 k) hi)]
          [(<= hi target) (values k grow hi)]
          [(>= lo target) (values k tail lo)]
          [else (values k (+ tail (* (- grow tail) (/ (- target lo) (- hi lo)))) target)])))

(define (draw-tree p r choose wrap draw interrupt)
  (define depth (hash-ref p 'depth))
  (define limit (hash-ref p 'leaves))
  (define ints (hash-set p 'kind "integer"))
  (define (decision q [decided 'random] [forced? (zero? q)])
    (wrap 'bool
          (lambda ()
            (choose (lambda ()
                      (and r (not forced?)
                           (if (eq? decided 'random)
                               (< (r) (floor (* (inexact->exact q) (expt 2 64))))
                               decided)))
                    (lambda (v) (bool-node v q forced?))
                    (lambda (v) (and (not forced?) (not (eq? v #f))))
                    #:forced? forced?))))
  (define target
    (if (and (>= limit 2) (decision 0.75))
        (wrap 'int
              (lambda ()
                (choose (lambda () (+ 2 (if r (arithmetic-shift (* (r) (sub1 limit)) -64) 0)))
                        (lambda (v) (int-node (hash 'lo 2 'hi limit) v))
                        (lambda (v) (if (and (exact-integer? v) (<= 2 v limit)) v (min 3 limit))))))
        1))
  (let attempt ([number 0] [reprices 0])
    (when (>= number 9) (interrupt))
    (define budget (max 1 (arithmetic-shift target (- number))))
    (define tail (/ 1.0 (- (* 2 (+ 2 number)) 1)))
    (define-values (boundary q _) (profile budget tail depth))
    (define leaves 0)
    (define (subtree d)
      (define prob (cond [(>= d depth) 0.0]
                         [(= budget 1) tail]
                         [(< d boundary) grow]
                         [(= d boundary) q]
                         [else tail]))
      (cond [(decision prob)
             (wrap 'pair (lambda ()
                           (for/list ([i 2])
                             (wrap "tree" (lambda () (subtree (add1 d)))))))]
            [else
             (when (= leaves limit) (raise 'retry))
             (set! leaves (add1 leaves))
             (draw ints)]))
    (define result (with-handlers ([(lambda (e) (eq? e 'retry)) values]) (subtree 0)))
    (cond [(eq? result 'retry) (attempt (add1 number) reprices)]
          [else
           (define-values (_k _p reachable) (profile budget 0.0 depth))
           (define retry? (and (> budget 1) (< (* 2 leaves) budget) (>= (* 2 reachable) budget)))
           (if (decision 0.5 retry? (>= reprices 2))
               (attempt (add1 number) (add1 reprices))
               result)])))
