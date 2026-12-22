#lang racket/base
(require racket/list "wire.rkt" "blob.rkt")

(define args (current-command-line-arguments))
(define data (if (zero? (vector-length args)) (read-corpus) (read-corpus (vector-ref args 0))))
(define (check ok context)
  (unless ok (error 'verify "inconsistent fixture ~s" context)))

(define runs (hash-ref data 'runs))
(check (pair? runs) 'runs)

(define (evaluate p xs)
  (define (bounded? n)
    (and (exact-integer? n) (<= (hash-ref p 'lo) n (hash-ref p 'hi))))
  (define score
    (case (hash-ref p 'kind)
      [("boolean") (check (and (= 1 (length xs)) (boolean? (car xs))) xs) 0]
      [("integer") (check (and (= 1 (length xs)) (bounded? (car xs))) xs) (car xs)]
      [("dependent")
       (check (and (= 3 (length xs)) (andmap bounded? xs)) xs)
       (define a (car xs))
       (define b (cadr xs))
       (check (<= (min a b) (caddr xs) (max a b)) xs)
       (caddr xs)]
      [("list")
       (check (and (= 1 (length xs)) (andmap bounded? (car xs))
                   (<= (hash-ref p 'minimum) (length (car xs)) (hash-ref p 'maximum))) xs)
       (apply + (car xs))]
      [else (error 'verify "unknown program ~s" p)]))
  (cond [(and (hash-ref p 'even_only #f) (odd? score)) "reject"]
        [(and (hash-has-key? p 'fail_at) (>= score (hash-ref p 'fail_at))) "fail"]
        [else "pass"]))

;; Parse the primitive tape independently of the candidate engine.
(define (validate p event)
  (define ns (hash-ref event 'choice_nodes))
  (define phase (hash-ref event 'phase))
  (define interrupted? (equal? (hash-ref event 'verdict) "interrupted"))
  (define (choice node type constraints forced?)
    (define v (hash-ref node 'value))
    (check (equal? node (hash 'value v 'type type 'constraints constraints 'was_forced forced?)) node)
    v)
  (define (int node a b)
    (define v (choice node "integer" (hash 'min_value a 'max_value b
                                           'shrink_towards 0 'weights 'null) #f))
    (check (and (exact-integer? v) (<= a v b)) node)
    v)
  (define (bounded n) (int n (hash-ref p 'lo) (hash-ref p 'hi)))
  (define (bool n prob forced?)
    (define v (choice n "boolean" (hash 'p prob) forced?))
    (check (boolean? v) n)
    v)
  (cond [(equal? phase "unreported")
         (check (and (eq? ns 'null) (equal? (hash-ref event 'verdict) "fail")) event)]
        [else
         (check (list? ns) event)
         (define xs
           (case (hash-ref p 'kind)
             [("integer") (check (= 1 (length ns)) ns) (list (bounded (car ns)))]
             [("boolean") (check (= 1 (length ns)) ns) (list (bool (car ns) 0.5 #f))]
             [("dependent")
              (check (= 3 (length ns)) ns)
              (define a (bounded (car ns)))
              (define b (bounded (cadr ns)))
              (list a b (int (caddr ns) (min a b) (max a b)))]
             [("list")
              (define m (hash-ref p 'minimum))
              (define cap (hash-ref p 'maximum))
              (define desired (- (min (max (* 2 m) (+ m 5)) (/ (+ m cap) 2)) m))
              (define prob (if (= desired (- cap m)) 0.99 (- 1.0 (/ 1.0 (+ 2 desired)))))
              (if (= m cap)
                  (begin
                    (check (and (not interrupted?) (= m (length ns))) event)
                    (list (map bounded ns)))
                  (let parse ([tape ns] [i 0] [items '()])
                (cond [(null? tape) (check interrupted? event) '()]
                      [(bool (car tape) prob (or (< i m) (= i cap)))
                       (check (< i cap) event)
                       (if (null? (cdr tape))
                           (begin (check interrupted? event) '())
                           (parse (cddr tape) (add1 i) (cons (bounded (cadr tape)) items)))]
                      [else (check (and (>= i m) (null? (cdr tape)) (not interrupted?)) event)
                            (list (reverse items))])))]))
         (check (equal? xs (hash-ref event 'draws)) event)]))

(for ([run (in-list runs)])
  (define seed (hash-ref run 'seed))
  (check (and (exact-integer? seed) (<= 0 seed) (< seed (expt 2 64))) seed)
  (define p (hash-ref run 'program))
  (define result (hash-ref run 'result))
  (define trace (hash-ref run 'trace))
  (check (pair? trace) p)
  (define failure #f)
  (for ([event (in-list trace)])
    (define draws (hash-ref event 'draws))
    (define verdict (hash-ref event 'verdict))
    (define phase (hash-ref event 'phase))
    (validate p event)
    (if (equal? phase "shrink")
        (check (boolean? (hash-ref event 'accepted)) event)
        (check (not (hash-has-key? event 'accepted)) event))
    (when (hash-ref event 'accepted #f) (check (equal? verdict "fail") event))
    (check (member phase '("generate" "unreported" "shrink" "final")) event)
    (if (equal? verdict "interrupted")
        (check (and (null? draws) (equal? phase "shrink")) event)
        (check (equal? verdict (evaluate p draws)) event))
    (when (equal? verdict "fail") (set! failure draws)))
  (check (equal? (hash-ref result 'status) (if failure "fail" "pass")) result)
  (when failure
    (check (equal? failure (hash-ref result 'draws)) result)
    (check (equal? (hash-ref (last trace) 'phase) "final") result)
    (check (equal? (blob-choices (hash-ref result 'blob))
                   (map (lambda (n) (hash-ref n 'value)) (hash-ref (last trace) 'choice_nodes))) result)))
(printf "Verified ~a runs in Racket.\n" (length runs))
