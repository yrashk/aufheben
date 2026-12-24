#lang racket/base
(require net/base64 racket/math racket/format racket/list "random.rkt" "engine.rkt" "atoms.rkt" "floats.rkt" "tree.rkt" "ipv4.rkt" "ipv6.rkt")
(provide composed? generate-composite replay-composite)

(define (composed? p)
  (member (hash-ref p 'kind) '("constant" "sample" "branch" "tuple" "sequence" "float" "weighted" "binary" "text" "characters"
                               "permutation" "subsequence" "unique" "set" "dict" "flatmap" "filter" "tree" "uuid" "ipv4" "ipv6")))

;; Labels express structural equality between spans. The actual numeric
;; labels never enter the random stream, only ordered groups of equal labels.
(define (label p)
  (case (hash-ref p 'kind)
    [("weighted") "boolean"]
    [("branch" "tuple") (cons (hash-ref p 'kind) (map label (hash-ref p 'parts)))]
    [("sequence") (list 'sequence (label (hash-ref p 'element)))]
    [else (hash-ref p 'kind)]))
(struct span (key start end) #:transparent)
(define (groups spans)
  (for/list ([ss (group-by span-key spans)]
             #:do [(define unique (remove-duplicates ss))]
             #:when (> (length unique) 1))
    (sort unique (lambda (a b)
                   (or (< (span-start a) (span-start b))
                       (and (= (span-start a) (span-start b)) (< (span-end a) (span-end b))))))))

;; Validate decoded choices before running any user predicate. Mutation may
;; normalize a proposal, but strict replay must consume it without repair.
(define (check-choice node)
  (define v (hash-ref node 'value))
  (define c (hash-ref node 'constraints))
  (define (size? n) (<= (hash-ref c 'min_size) n (hash-ref c 'max_size)))
  (define (real-value x)
    (cond [(flonum? x) x]
          [(and (pair? x) (equal? (car x) "float"))
           (floating-point-bytes->real (integer->integer-bytes (cadr x) 8 #f #f) #f)]
          [else (error 'replay "expected float")]))
  (define ok?
    (case (hash-ref node 'type)
      [("integer") (and (exact-integer? v) (<= (hash-ref c 'min_value) v (hash-ref c 'max_value)))]
      [("boolean")
       (define q (hash-ref c 'p))
       (and (boolean? v) (if v (> q 0) (< q 1)))]
      [("float")
       (define x (real-value v))
       (define lo (real-value (hash-ref c 'min_value)))
       (define hi (real-value (hash-ref c 'max_value)))
       (if (nan? x) (hash-ref c 'allow_nan)
           (and (<= lo x hi) (or (not (infinite? x)) (hash-ref c 'allow_infinity))
                (not (and (eqv? x -0.0) (eqv? lo 0.0)))
                (not (and (eqv? x 0.0) (eqv? hi -0.0)))
                (or (zero? x) (>= (abs x) (hash-ref c 'smallest_nonzero_magnitude)))))]
      [("bytes")
       (and (pair? v) (equal? (car v) "bytes")
            (size? (bytes-length (base64-decode (string->bytes/latin-1 (cadr v))))))]
      [("string")
       (and (string? v) (size? (string-length v))
            (for/and ([ch (in-string v)])
              (for/or ([span (hash-ref c 'intervals)])
                (<= (car span) (char->integer ch) (cadr span)))))]
      [else #f]))
  (unless ok? (error 'replay "incompatible ~a choice" (hash-ref node 'type))))

(define (execute p r [prefix '()] [strict? #f])
  (define-values (params float-params) (if r (parameters r 'both) (values #f #f)))
  (define position 0)
  (define tape '())
  (define spans '())
  (define (wrap key thunk)
    (define start position)
    ;; Preserve opening order even when a parent and its first child
    ;; start at the same choice position.
    (define slot (box #f))
    (set! spans (cons slot spans))
    ;; Unfinished recursive attempts still contribute mutation spans.
    (dynamic-wind void thunk (lambda () (set-box! slot (span key start position)))))
  (define (choose produce make [normalize values] #:forced? [forced? #f])
    (when (and strict? (not forced?) (null? prefix)) (error 'replay "missing choice"))
    (define original (and strict? (pair? prefix) (car prefix)))
    (define v (if (null? prefix) (produce)
                  (begin0 (normalize (car prefix)) (set! prefix (cdr prefix)))))
    (set! position (add1 position))
    (define node (make v))
    (when strict?
      (unless (or forced? (equal? original v)) (error 'replay "choice required normalization"))
      (check-choice node))
    (set! tape (cons node tape))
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
  (define flag (hash 'kind "boolean"))
  (define (int-spec spec) (hash-set spec 'kind "integer"))
  (define (interrupt) (raise 'interrupted))
  (define (more? spec i [stop? #f])
    (define a (hash-ref spec 'minimum))
    (define b (hash-ref spec 'maximum))
    (define prob (probability spec))
    (define forced? (or stop? (< i a) (= i b)))
    (if (= a b) (< i a)
        (choose (lambda () (or (< i a) (and (not forced?) r (coin r prob))))
                (lambda (v) (bool-node v prob forced?))
                (lambda (v) (if forced? (< i a) (not (eq? v #f))))
                #:forced? forced?)))
  (define (draw spec)
    (wrap (label spec)
          (lambda ()
            (case (hash-ref spec 'kind)
              [("uuid")
               (define (word)
                 (define hi (sub1 (expt 2 64)))
                 (choose (lambda () (if r (integer-draw r params 0 hi) 0))
                         (lambda (x) (int-node (hash 'lo 0 'hi hi) x))))
               (define version (hash-ref spec 'version))
               (define n
                 (if (and (hash-ref spec 'allow_nil)
                          (choose (lambda () (and r (< (unit r) 0.1)))
                                  (lambda (x) (bool-node x 0.1 #f))))
                     0
                     (let ([raw (+ (arithmetic-shift (word) 64) (word))])
                       (if (zero? version) (max 1 raw)
                           (bitwise-ior (bitwise-and raw #xffffffffffff0fff3fffffffffffffff)
                                        (arithmetic-shift version 76) (expt 2 63))))))
               (~r n #:base 16 #:min-width 32 #:pad-string "0")]
              [("ipv4" "ipv6")
               ((if (equal? (hash-ref spec (quote kind)) "ipv6") draw-ipv6 draw-ipv4) spec (lambda (lo hi)
                 (choose (lambda () (if r (integer-draw r params lo hi) lo))
                         (lambda (v) (int-node (hash (quote lo) lo (quote hi) hi) v)))))]
              [("tree") (draw-tree spec r choose wrap draw interrupt)]
              [("float") (draw-float spec r float-params choose)]
              [("characters")
               (draw-sized (hash 'kind "text" 'minimum 1 'maximum 1
                                 'intervals (character-ranges spec)) r choose)]
              [("text" "binary")
               (if (equal? (hash-ref spec 'alphabet #f) "")
                   (if (zero? (hash-ref spec 'minimum)) ""
                       (error 'text "empty alphabet requires a zero minimum"))
                   (draw-sized spec r choose))]
              [("weighted" "boolean")
               ;; Both constructors create the same pair of spans. Only
               ;; the choice carries the probability during a copy.
               (define q (hash-ref spec 'p 0.5))
               (define forced? (or (= q 0) (= q 1)))
               (wrap 'bool
                     (lambda ()
                       (choose (lambda ()
                                 (or (= q 1)
                                     (and r (not forced?)
                                          (< (r) (floor (* (inexact->exact q) (expt 2 64)))))))
                               (lambda (v) (bool-node v q forced?))
                               (lambda (v) (if forced? (= q 1) (not (eq? v #f))))
                               #:forced? forced?)))]
              [("integer") (integer spec)]
              [("affine")
               (+ (hash-ref spec 'offset)
                  (* (hash-ref spec 'scale) (wrap "integer" (lambda () (integer spec)))))]
              [("constant") (hash-ref spec 'value)]
              [("sample") (pick (hash-ref spec 'values))]
              [("tuple") (map draw (hash-ref spec 'parts))]
              [("branch") (draw (pick (hash-ref spec 'parts)))]
              [("sequence")
               (let loop ([i 0])
                 (if (more? spec i) (cons (draw (hash-ref spec 'element)) (loop (add1 i))) '()))]
              [("filter")
               (or (for/or ([i 3])
                     (define x (wrap 'attempt (lambda () (draw (int-spec spec)))))
                     (and (not (zero? (modulo x (hash-ref spec 'divisor)))) x))
                   (interrupt))]
              [("flatmap")
               (define n (draw (int-spec spec)))
               (list n (for/list ([i n]) (draw flag)))]
              [("unique" "set")
               (define xs
                 (let loop ([acc '()] [rejections 0])
                   (define i (length acc))
                   (define stop? (> rejections (max 3 (* 2 i))))
                   (when (and stop? (< i (hash-ref spec 'minimum))) (interrupt))
                   (cond [(not (more? spec i stop?)) (reverse acc)]
                         [else
                          (define x (draw (int-spec spec)))
                          (if (member x acc) (loop acc (add1 rejections))
                              (loop (cons x acc) rejections))])))
               (if (equal? (hash-ref spec 'kind) "set") (list "set" (sort xs <)) xs)]
              [("permutation" "subsequence" "dict")
               (define items (hash-ref spec 'values))
               (define kind (hash-ref spec 'kind))
               (define indices
                 (let loop ([left (range (length items))] [i 0])
                   (if (and (pair? left) (or (equal? kind "permutation") (more? spec i)))
                       (let* ([j (pick left)]
                              [v (if (equal? kind "dict")
                                     (cons (string->symbol (list-ref items j)) (draw flag)) j)])
                         (cons v (loop (remove j left) (add1 i)))) '())))
               (if (equal? kind "dict") (make-immutable-hash indices)
                   (map (lambda (i) (list-ref items i))
                        (if (equal? kind "subsequence") (sort indices <) indices)))]
              [else (error 'draw "unsupported element ~s" spec)]))))
  (define value (with-handlers ([(lambda (v) (eq? v 'interrupted)) values]) (draw p)))
  (define aborted? (eq? value 'interrupted))
  (when (and strict? aborted?) (error 'replay "incomplete replay"))
  (define ok? (or aborted? ((hash-ref p 'predicate (lambda () (lambda (_) #t))) value)))
  (values (hash 'draws (if aborted? '() (list value)) 'choice_nodes (reverse tape) 'phase "generate"
                'verdict (cond [aborted? "interrupted"] [ok? "pass"] [else "fail"]))
          (if aborted? '() (map unbox (reverse spans)))))

(define (replay-composite p choices)
  (define-values (event _) (execute p #f choices #t))
  (hash-set event 'phase "final"))

(define (generate-composite p rng budget)
  (define seen (make-hash))
  (define log '())
  (define valid 0)
  (define invalid 0)
  (define (done?)
    (or (>= valid budget) (generation-stop p valid invalid)
        (and (pair? log) (or (null? (hash-ref (car log) 'choice_nodes))
                             (equal? "fail" (hash-ref (car log) 'verdict))))))
  (define (emit r [prefix '()])
    (define-values (e spans) (execute p r prefix))
    (set! log (cons e log))
    (when (equal? "pass" (hash-ref e 'verdict)) (set! valid (add1 valid)))
    (when (equal? "interrupted" (hash-ref e 'verdict)) (set! invalid (add1 invalid)))
    (define ns (hash-ref e 'choice_nodes))
    (define vs (map (lambda (n) (hash-ref n 'value)) ns))
    (hash-set! seen vs #t)
    (values ns vs spans))
  (when (> budget 1) (emit #f))
  (let loop ()
    (unless (done?)
      (define-values (ns vs spans) (emit (spawn rng)))
      (define candidates (groups spans))
      (when (and (>= valid 10) (pair? candidates))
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
            (define proposal
              (cond [(<= (span-end b) (span-end a))
                     ;; The inner span is replaced by its enclosing subtree.
                     (append (take vs (span-start b)) (drop vs (span-start a)))]
                    [else
                     (define src (if (bitwise-bit-set? (rng) 63) a b))
                     (define repl (take (drop vs (span-start src)) (- (span-end src) (span-start src))))
                     (append (take vs (span-start a)) repl
                             (take (drop vs (span-end a)) (- (span-start b) (span-end a)))
                             repl (drop vs (span-end b)))]))
            (unless (hash-has-key? seen proposal)
              (emit (spawn rng) proposal)))))
      (loop)))
  (reverse log))
