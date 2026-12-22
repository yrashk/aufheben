#lang racket/base
(require racket/list "random.rkt" "engine.rkt")
(provide composed? generate-composite)

(define (composed? p)
  (member (hash-ref p 'kind) '("constant" "sample" "branch" "tuple" "sequence")))

;; Labels express structural equality between spans. The actual numeric
;; labels never enter the random stream, only ordered groups of equal labels.
(define (label p)
  (case (hash-ref p 'kind)
    [("branch" "tuple") (cons (hash-ref p 'kind) (map label (hash-ref p 'parts)))]
    [("sequence") (list 'sequence (label (hash-ref p 'element)))]
    [else (hash-ref p 'kind)]))
(struct span (key start end) #:transparent)
(define (groups spans)
  (for/list ([ss (group-by span-key spans)]
             #:do [(define unique (remove-duplicates ss))]
             #:when (> (length unique) 1))
    unique))

(define (execute p r [prefix '()])
  (define params (and r (parameters r)))
  (define position 0)
  (define tape '())
  (define spans '())
  (define (wrap key thunk)
    (define start position)
    ;; Preserve opening order even when a parent and its first child
    ;; start at the same choice position.
    (define slot (box #f))
    (set! spans (cons slot spans))
    (define value (thunk))
    (set-box! slot (span key start position))
    value)
  (define (choose produce make [normalize values])
    (define v (if (null? prefix) (produce)
                  (begin0 (normalize (car prefix)) (set! prefix (cdr prefix)))))
    (set! position (add1 position))
    (set! tape (cons (make v) tape))
    v)
  (define (integer spec)
    (define lo (hash-ref spec 'lo))
    (define hi (hash-ref spec 'hi))
    (wrap 'int
          (lambda ()
            (choose (lambda () (if r (integer-draw r params lo hi) (max lo (min 0 hi))))
                    (lambda (v) (int-node spec v))
                    (lambda (v)
                      ;; Probe replays have no source node metadata, so a
                      ;; mismatched choice takes the requested kind's unit.
                      (define center (max lo (min 0 hi)))
                      (cond [(and (exact-integer? v) (<= lo v hi)) v]
                            [(< center hi) (add1 center)]
                            [(> center lo) (sub1 center)]
                            [else center]))))))
  (define (pick items)
    (list-ref items (integer (hash 'lo 0 'hi (sub1 (length items))))))
  (define (draw spec)
    (wrap (label spec)
          (lambda ()
            (case (hash-ref spec 'kind)
              [("boolean")
               (wrap 'bool (lambda ()
                             (choose (lambda () (and r (< (unit r) 0.5)))
                                     (lambda (v) (bool-node v 0.5 #f)) (lambda (v) (not (eq? v #f))))))]
              [("integer") (integer spec)]
              [("affine")
               (+ (hash-ref spec 'offset)
                  (* (hash-ref spec 'scale) (wrap "integer" (lambda () (integer spec)))))]
              [("constant") (hash-ref spec 'value)]
              [("sample") (pick (hash-ref spec 'values))]
              [("tuple") (map draw (hash-ref spec 'parts))]
              [("branch") (draw (pick (hash-ref spec 'parts)))]
              [("sequence")
               (define a (hash-ref spec 'minimum))
               (define b (hash-ref spec 'maximum))
               (define prob (probability spec))
               (let loop ([i 0])
                 (define forced? (or (< i a) (= i b)))
                 (define more?
                   (if (= a b) (< i a)
                       (choose (lambda () (or (< i a) (and (< i b) r (coin r prob))))
                               (lambda (v) (bool-node v prob forced?))
                               (lambda (v) (if forced? (< i a) (not (eq? v #f)))))))
                 (if more? (cons (draw (hash-ref spec 'element)) (loop (add1 i))) '()))]
              [else (error 'draw "unsupported element ~s" spec)]))))
  (define value (draw p))
  (define ok? ((hash-ref p 'predicate (lambda () (lambda (_) #t))) value))
  (values (hash 'draws (list value) 'choice_nodes (reverse tape) 'phase "generate"
                'verdict (if ok? "pass" "fail"))
          (map unbox (reverse spans))))

(define (generate-composite p rng budget)
  (define seen (make-hash))
  (define log '())
  (define (done?)
    (or (>= (length log) budget)
        (and (pair? log) (or (null? (hash-ref (car log) 'choice_nodes))
                             (equal? "fail" (hash-ref (car log) 'verdict))))))
  (define (emit r [prefix '()])
    (define-values (e spans) (execute p r prefix))
    (set! log (cons e log))
    (define ns (hash-ref e 'choice_nodes))
    (define vs (map (lambda (n) (hash-ref n 'value)) ns))
    (hash-set! seen vs #t)
    (values ns vs spans))
  (when (> budget 1) (emit #f))
  (let loop ()
    (unless (done?)
      (define-values (ns vs spans) (emit (spawn rng)))
      (define candidates (groups spans))
      (when (and (>= (length log) 10) (pair? candidates))
        (for ([attempt 5] #:break (done?))
          (define group (list-ref candidates (index rng (length candidates))))
          (define i (index rng (length group)))
          (define j0 (index rng (sub1 (length group))))
          (define j (if (>= j0 i) (add1 j0) j0))
          (define a (list-ref group (min i j)))
          (define b (list-ref group (max i j)))
          (define (kind s) (hash-ref (list-ref ns (span-start s)) 'constraints))
          (when (and (< (span-start a) (span-end a)) (< (span-start b) (span-end b))
                     (equal? (kind a) (kind b)))
            (define src (if (bitwise-bit-set? (rng) 63) a b))
            (define repl (take (drop vs (span-start src)) (- (span-end src) (span-start src))))
            (define proposal
              (append (take vs (span-start a)) repl
                      (take (drop vs (span-end a)) (- (span-start b) (span-end a)))
                      repl (drop vs (span-end b))))
            (unless (hash-has-key? seen proposal)
              (emit (spawn rng) proposal)))))
      (loop)))
  (reverse log))
