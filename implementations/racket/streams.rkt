#lang racket/base
(require racket/list "blob.rkt" "engine.rkt" "random.rkt")
(provide stream-event run-streams chain-nodes)

;; The parent holds the child at its creation position. Materialize the
;; observation only after the last draw, including later visits to children.
(struct stream (rng tape depth [nodes #:mutable]) #:transparent)
(define (record! s v) (set-stream-nodes! s (cons v (stream-nodes s))))
(define (next! s)
  (define rest (unbox (stream-tape s)))
  (when (null? rest) (error 'replay "exhausted stream"))
  (set-box! (stream-tape s) (cdr rest))
  (car rest))

;; The pinned Python frontend emits a generator and primitive span for
;; each direct draw. Positions count child records, not their descendants.
(define integer-labels '("12151622342271564127" "4292566895643532246"))
(define (clone-node nodes spans)
  (hash 'type "clone" 'value nodes 'was_forced #f 'constraints (hash 'spans spans)))
(define (observation s)
  (define nodes (map (lambda (x) (if (stream? x) (observation x) x))
                     (reverse (stream-nodes s))))
  (define spans
    (for*/list ([(node i) (in-indexed nodes)]
                [label (case (hash-ref node 'type)
                         [("integer") integer-labels]
                         [("boolean") '("11831254163728645249" "14264759746430117512")]
                         [else '()])])
      (list label i (add1 i) #f)))
  (clone-node nodes spans))

;; Exhaustion while drawing the leaf still opens both integer spans.
;; Exhaustion while requesting another clone opens neither.
(define (chain-nodes depth level nodes)
  (for/fold ([child nodes]) ([i (in-range level 0 -1)])
    (define spans
      (if (= i depth)
          (for/list ([label integer-labels]) (list label 0 (length child) #f))
          '()))
    (list (clone-node child spans))))

(define (stream-event p rng [tape #f])
  (define lo (hash-ref p 'lo))
  (define hi (hash-ref p 'hi))
  (define steps (hash-ref p 'steps))
  (define streams (make-vector (add1 (length steps)) #f))
  (define count 1)
  (define root (stream rng (and tape (box tape)) 0 '()))
  (vector-set! streams 0 root)
  (define params (and rng (parameters rng)))
  (define draws '())
  (for ([step steps])
    (define s (vector-ref streams (cadr step)))
    (define r (stream-rng s))
    (define x (and tape (next! s)))
    (case (car step)
      [("clone")
       (when (>= (stream-depth s) 100) (error 'clone "depth limit"))
       (define child (stream (and r (spawn r)) (and tape (box (clone-record-children x)))
                             (add1 (stream-depth s)) '()))
       (record! s child)
       (vector-set! streams count child)
       (set! count (add1 count))]
      [("int")
       (define v (cond [tape x] [r (integer-draw r params lo hi)] [else (max lo (min hi 0))]))
       (unless (and (exact-integer? v) (<= lo v hi)) (error 'replay "invalid integer"))
       (record! s (int-node p v))
       (set! draws (cons v draws))]
      [("boolean")
       (define v (if tape x (and r (< (r) (expt 2 63)))))
       (unless (boolean? v) (error 'replay "invalid Boolean"))
       (record! s (bool-node v 0.5 #f))
       (set! draws (cons v draws))]
      [else (error 'stream "unknown operation")]))
  (define total (for/sum ([v draws]) (if (boolean? v) (if v 1 0) v)))
  (define outcome
    (if (hash-has-key? p 'predicate)
        (if (apply (hash-ref p 'predicate) (reverse draws)) "pass" "fail")
        (verdict p (list total))))
  (hash 'phase (if tape "final" "generate") 'draws (reverse draws)
        'verdict outcome 'choice_nodes (hash-ref (observation root) 'value)))

;; Only top-level spans participate in the parent mutation pass. Children
;; reproduce their own choices, even when the root donor changes.
(define (mutate! root nodes seen execute!)
  (define tape (nodes->choices nodes))
  (define labels (remove-duplicates (map (lambda (n) (hash-ref n 'type)) nodes)))
  (define groups
    (for/list ([kind labels] #:unless (equal? kind "clone")
               #:do [(define slots (for/list ([(n i) (in-indexed nodes)]
                                              #:when (equal? kind (hash-ref n 'type))) i))]
               #:when (> (length slots) 1))
      slots))
  (unless (null? groups)
    (for ([_ 5])
      ;; Each direct primitive contributes two labels with identical slots.
      (define g (list-ref groups (quotient (index root (* 2 (length groups))) 2)))
      (define a (index root (length g)))
      (define j (index root (sub1 (length g))))
      (define b (if (>= j a) (add1 j) j))
      (define left (list-ref g (min a b)))
      (define right (list-ref g (max a b)))
      (define donor (if (bitwise-bit-set? (root) 63) left right))
      (define candidate (list-set tape (- (+ left right) donor) (list-ref tape donor)))
      (unless (hash-has-key? seen candidate)
        (execute! candidate)))))

(define (run-streams p seed budget shrink)
  (define steps (hash-ref p 'steps))
  (define depth (if (hash-ref p 'shrink #f) (sub1 (length steps)) 0))
  (when (hash-ref p 'shrink #f)
    (unless (and (positive? depth)
                 (equal? steps (append (for/list ([i depth]) (list "clone" i))
                                       (list (list "int" depth)))))
      (error 'run "clone shrinking requires one integer at the end of a chain")))
  (define root (seeded seed))
  (define history '())
  (define seen (make-hash))
  (define calls 0)
  (let/ec finish
    (define (execute! prefix)
      (define rng (and (or (> calls 0) (= budget 1)) (spawn root)))
      (define event (hash-set (stream-event p rng prefix) 'phase "generate"))
      (define nodes (hash-ref event 'choice_nodes))
      (define tape (nodes->choices nodes))
      (hash-set! seen tape #t)
      (set! history (cons event history))
      (set! calls (add1 calls))
      (when (equal? (hash-ref event 'verdict) "fail")
        (when (positive? depth)
          (call-with-values
            (lambda () (shrink (hash-set p 'kind "integer") root (reverse history)
                               (hash-ref event 'draws) depth))
            finish))
        (define blob (failure-blob tape))
        (for ([j 4])
          (define confirmation (stream-event p #f tape))
          (unless (equal? (hash-ref confirmation 'verdict) "fail")
            (error 'run "clone failure did not reproduce"))
          (set! history (cons (hash-set* confirmation 'phase "unreported" 'choice_nodes 'null) history)))
        (define final (stream-event p #f (blob-choices blob)))
        (unless (equal? (hash-ref final 'verdict) "fail")
          (error 'run "clone failure did not reproduce"))
        (finish (reverse (cons final history))
                (hash 'status "fail" 'draws (hash-ref final 'draws) 'blob blob)))
      (when (= calls budget) (finish (reverse history) (hash 'status "pass")))
      (when (and (not prefix) (>= calls 10)) (mutate! root nodes seen execute!)))
    (let loop () (execute! #f) (loop))))
