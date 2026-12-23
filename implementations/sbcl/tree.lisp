(in-package #:aufheben)

(defun tree-target (maximum)
  ;; The leaf target uses a uniform 64-bit index rather than the biased
  ;; integer sampler. Even a singleton range consumes one word.
  (if (and (>= maximum 2) (boolean-choice 0.75d0))
      (let ((x (next-choice (lambda (y) (and (integerp y) (<= 2 y maximum)))
                            (lambda (source)
                              (if source (+ 2 (uniform-index (source-rng source) (1- maximum) 64)) 2))
                            (lambda () (min 3 maximum)))))
        (record-span :int)
        (push (list :type "integer" :value x :was-forced nil
                    :constraints (list :min-value 2 :max-value maximum :shrink-towards 0 :weights :null))
              (trial-nodes *trial*))
        x)
      1))

(defun tree-profile (depth target tail)
  ;; Every closed branch has exactly two children. Find the boundary
  ;; where the fast-growing prefix gives way to the lower tail probability.
  (when (zerop depth) (return-from tree-profile (values 0 tail 1d0)))
  (let* ((grow 0.95d0)
         (lo (/ (- 1d0 tail) (- 1d0 (* 2d0 tail))))
         (hi (+ (- 1d0 grow) (* grow 2d0 lo)))
         (boundary 0))
    (loop while (and (< hi target) (< boundary (min depth 4096))) do
      (let ((next (+ (- 1d0 grow) (* grow 2d0 hi))))
        (when (< (- next hi) 1d-9) (return))
        (setf lo hi hi next)
        (incf boundary)))
    (cond ((<= hi target) (values boundary grow hi))
          ((>= lo target) (values boundary tail lo))
          (t (values boundary (+ tail (* (- grow tail) (/ (- target lo) (- hi lo)))) target)))))

;; A forced tree decision consumes a slot when present but does not
;; depend on its type or value. A missing final forced stop is valid.
(defun tree-flag (p forced &optional decision)
  (if forced
      (progn
        (pop (trial-tape *trial*))
        (record-span :bool)
        (push (list :type "boolean" :value nil :was-forced t :constraints (list :p p))
              (trial-nodes *trial*))
        nil)
      (boolean-choice p nil decision)))

(defun tree-attempt (leaf depth maximum effective tail retry)
  (let ((leaves 0))
    (multiple-value-bind (boundary middle) (tree-profile depth effective tail)
      (labels ((visit (level)
                 (let ((p (cond ((>= level depth) 0d0)
                                ((= effective 1) tail)
                                ((< level boundary) 0.95d0)
                                ((= level boundary) middle)
                                (t tail))))
                   (if (tree-flag p (zerop p))
                       (let ((child (grouped :tree (lambda () (visit (1+ level))))))
                         (funcall (tuples (list child child) :label :pair)))
                       (progn
                         ;; The over-budget leaf records its branch choice
                         ;; but has no value and no retry flag.
                         (when (>= leaves maximum) (throw retry nil))
                         (incf leaves)
                         (funcall leaf))))))
        (values (visit 0) leaves)))))

(defun binary-trees (leaf depth maximum)
  "Generate a leaf or a two-element vector of subtrees within DEPTH and MAXIMUM leaves."
  (check-type depth (integer 0 *))
  (check-type maximum (unsigned-byte 64))
  (grouped :tree
    (lambda ()
      (let ((target (tree-target maximum)) (reprices 0) (retry (gensym)))
        (loop for attempt below 9
              for effective = (max 1 (ash target (- attempt)))
              ;; The binary arity estimate is always two, so each retry
              ;; adds two to the denominator of the tail probability.
              for tail = (/ 1d0 (+ 3 (* 2 attempt)))
              do (catch retry
                   (multiple-value-bind (tree leaves)
                       (tree-attempt leaf depth maximum effective tail retry)
                     ;; A completed tree that undershoots its reachable target
                     ;; can restart twice. This flag does not advance the RNG.
                     (flet ((undersized ()
                              (and (< (* 2 leaves) effective)
                                   (<= effective (* 2 (nth-value 2 (tree-profile depth effective 0d0)))))))
                       (if (tree-flag 0.5d0 (>= reprices 2) #'undersized)
                           (incf reprices)
                           (return tree)))))
              finally (throw *exit* :interrupted))))))
