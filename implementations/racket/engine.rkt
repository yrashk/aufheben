#lang racket/base
(require racket/list "random.rkt")
(provide generate evaluate nodes verdict bool-node int-node probability generation-stop)
(define (int-node p x)
  (hash 'type "integer" 'value x 'was_forced #f
        'constraints (hash 'min_value (hash-ref p 'lo) 'max_value (hash-ref p 'hi)
                           'shrink_towards 0 'weights 'null)))
(define (bool-node v prob forced)
  (hash 'type "boolean" 'value v 'constraints (hash 'p prob) 'was_forced forced))
(define (probability p)
  (define a (hash-ref p 'minimum))
  (define b (hash-ref p 'maximum))
  (define extra (min (max a 5) (/ (- b a) 2)))
  (if (= extra (- b a)) 0.99 (- 1.0 (/ 1.0 (+ 2 extra)))))
(define (bounds a b) (hash 'lo (min a b) 'hi (max a b)))
(define (element-bounds p n)
  (if (hash-ref p 'sized #f)
      (hash-set p 'hi (quotient (hash-ref p 'hi) (max n 1))) p))
(define (nodes p xs)
  (case (hash-ref p 'kind)
    [("boolean") (list (bool-node (car xs) 0.5 #f))]
    [("integer") (list (int-node p (car xs)))]
    [("counted" "counted-sum") (define elem (element-bounds p (car xs)))
                 (cons (int-node p (car xs)) (map (lambda (x) (int-node elem x)) (cdr xs)))]
    [("dependent") (list (int-node p (car xs)) (int-node p (cadr xs))
                         (int-node (bounds (car xs) (cadr xs)) (caddr xs)))]
    [("list")
     (define prob (probability p))
     (if (= (hash-ref p 'minimum) (hash-ref p 'maximum))
         (map (lambda (x) (int-node p x)) (car xs))
         (let loop ([items (car xs)] [i 0])
       (if (null? items)
           (list (bool-node #f prob (= i (hash-ref p 'maximum))))
           (list* (bool-node #t prob (< i (hash-ref p 'minimum)))
                  (int-node p (car items)) (loop (cdr items) (add1 i))))))]))
(define (verdict p xs)
  (define x (cond [(equal? (hash-ref p 'kind) "counted-sum") (apply + (cdr xs))]
                  [(equal? (hash-ref p 'kind) "dependent") (caddr xs)]
                  [(list? (car xs)) (apply + (car xs))]
                  [else (car xs)]))
  (cond [(hash-has-key? p 'judge) ((hash-ref p 'judge) x)]
        [(and (hash-ref p 'even_only #f) (odd? x)) "reject"]
        [(and (hash-has-key? p 'multiple_of)
              (not (zero? (modulo x (hash-ref p 'multiple_of))))) "reject"]
        [(and (hash-has-key? p 'fail_at) (<= (hash-ref p 'fail_at) x (hash-ref p 'fail_through x))) "fail"]
        [(and (hash-has-key? p 'predicate) (not (apply (hash-ref p 'predicate) xs))) "fail"]
        [else "pass"]))
(define (evaluate p xs phase)
  (hash 'phase phase 'draws xs 'verdict (verdict p xs)
        'choice_nodes (if (equal? phase "unreported") 'null (nodes p xs))))
(define (sample p r)
  (define params (and r (parameters r)))
  (define (int q)
    (define lo (hash-ref q 'lo))
    (define hi (hash-ref q 'hi))
    (if r (integer-draw r params lo hi) (max lo (min 0 hi))))
  (case (hash-ref p 'kind)
    [("boolean") (list (and r (< (unit r) 0.5)))]
    [("integer") (list (int p))]
    [("counted" "counted-sum")
     (define n (int p))
     (define elem (element-bounds p n))
     (cons n (for/list ([i n]) (int elem)))]
    [("dependent")
     (define a (int p))
     (define b (int p))
     (list a b (int (bounds a b)))]
    [("list")
     (list (let loop ([i 0])
             (if (or (< i (hash-ref p 'minimum))
                     (and (< i (hash-ref p 'maximum)) r (coin r (probability p))))
                 (cons (int p) (loop (add1 i))) '())))]
    [else (error 'sample "unsupported ~s" p)]))

;; Hegel checks the first 50 invalid attempts only until 10 valid
;; cases. The independent generation cutoff is strict and scales with
;; valid count, including when the health check is suppressed.
(define (generation-stop p valid invalid)
  (cond [(and (< valid 10) (>= invalid 50) (not (hash-ref p 'suppress_filter #f)))
         (hash 'status "health_check" 'check "filter_too_much")]
        [(> invalid (+ 458 (* 100 valid)))
         (hash 'status (if (zero? valid) "unsatisfiable" "pass"))]
        [else #f]))

;; After the health check warmup, repeat one integer span in another
;; position. Both nested span labels select the same group in these programs.
(define (generate p rng budget)
  (define seen (make-hash))
  (define log '())
  (define valid 0)
  (define invalid 0)
  (define (emit xs)
    (hash-set! seen xs #t)
    (define e (evaluate p xs "generate"))
    (set! log (cons e log))
    (when (equal? (hash-ref e 'verdict) "reject") (set! invalid (add1 invalid)))
    (when (equal? (hash-ref e 'verdict) "pass") (set! valid (add1 valid))))
  (define (done?) (or (and (pair? log) (null? (hash-ref (car log) 'choice_nodes)))
                      (>= valid budget) (generation-stop p valid invalid)
                      (and (pair? log) (equal? "fail" (hash-ref (car log) 'verdict)))))
  (define (mutate xs)
    (define collection? (list? (car xs)))
    (define counted? (member (hash-ref p 'kind) '("counted" "counted-sum")))
    (define vs (if collection? (car xs) xs))
    (define n (length vs))
    (when (> n 1)
      (for ([i 5] #:break (done?))
        (index rng 2)
        (define a (index rng n))
        (define b0 (index rng (sub1 n)))
        (define b (if (>= b0 a) (add1 b0) b0))
        (when (if counted?
                  (or (positive? (min a b)) (= (car vs) 1) (not (hash-ref p 'sized #f)))
                  (or collection? (< (max a b) 2)
                  (and (= (min (car vs) (cadr vs)) (hash-ref p 'lo))
                       (= (max (car vs) (cadr vs)) (hash-ref p 'hi)))))
          (define donor (if (bitwise-bit-set? (rng) 63) (min a b) (max a b)))
          (define replacement (list-set vs (- (+ a b) donor) (list-ref vs donor)))
          (define proposal (if collection? (list replacement) replacement))
          (unless (hash-has-key? seen proposal)
            (define r (spawn rng))
            (emit
             (cond
               [collection? proposal]
               [counted?
                (define needed (add1 (car proposal)))
                (define params (parameters r))
                (define hi (hash-ref (element-bounds p (car proposal)) 'hi))
                (cons (car proposal)
                      (for/list ([k (in-range 1 needed)])
                        (cond [(>= k n) (integer-draw r params 0 hi)]
                              [(> (list-ref proposal k) hi) (min 1 hi)]
                              [else (list-ref proposal k)])))]
               [else
                (define x (car proposal))
                (define y (cadr proposal))
                (define z (caddr proposal))
                (if (<= (min x y) z (max x y)) proposal
                    (list x y (max (min x y) (min 0 (max x y)))))])))))))
  (when (> budget 1) (emit (sample p #f)))
  (let loop ()
    (unless (done?)
      (define xs (sample p (spawn rng)))
      (emit xs)
      (when (and (>= valid 10) (equal? "pass" (hash-ref (car log) 'verdict))) (mutate xs))
      (loop)))
  (reverse log))
