(in-package #:aufheben)

(defstruct failure blob values)
(defstruct trial source tape mode nodes draws spans)
(defvar *trial*)
(defvar *exit*)

(defun assume (predicate)
  (unless predicate (throw *exit* :reject)))

(defun fail () (throw *exit* :fail))

(defun span-group (label)
  (or (assoc label (trial-spans *trial*) :test #'equal)
      (car (push (list label) (trial-spans *trial*)))))

(defun record-span (label &optional empty)
  (let ((i (length (trial-nodes *trial*))))
    (pushnew (cons i (if empty i (1+ i))) (cdr (span-group label)) :test #'equal)))

(defun grouped (label generator)
  ;; Register at entry so the parent precedes its children in the group order.
  (lambda ()
    (let ((group (span-group label)) (start (length (trial-nodes *trial*))))
      (prog1 (funcall generator)
        (pushnew (cons start (length (trial-nodes *trial*))) (cdr group) :test #'equal)))))

(defun draw (generator)
  (let ((x (funcall generator)))
    (push x (trial-draws *trial*))
    x))

(defun next-choice (valid sample repair)
  (let ((tape (trial-tape *trial*)))
    (cond (tape
           (let ((x (pop (trial-tape *trial*))))
             (cond ((funcall valid x) x)
                   ((eq :replay (trial-mode *trial*)) (error "Incompatible choice"))
                   (t (funcall repair)))))
          ((eq :replay (trial-mode *trial*)) (error "Tape ended early"))
          (t (funcall sample (trial-source *trial*))))))

(defun integer-choice (lo hi &optional dependent)
  (record-span :int)
  (let ((x (next-choice (lambda (y) (and (integerp y) (<= lo y hi)))
                        (lambda (source) (sample-integer source lo hi))
                        (lambda ()
                          ;; A copied span may shift a different type into this position.
                          (let ((center (max lo (min 0 hi))))
                            (cond (dependent center) ((< center hi) (1+ center))
                                  ((> center lo) (1- center)) (t center)))))))
    (push (list :type "integer" :value x :was-forced nil
                :constraints (list :min-value lo :max-value hi :shrink-towards 0 :weights :null))
          (trial-nodes *trial*))
    x))

(defun integers (lo hi &key dependent)
  (check-type lo integer)
  (check-type hi integer)
  (assert (<= lo hi))
  (lambda ()
    (record-span :integer)
    (integer-choice lo hi dependent)))

(defun booleans (&optional (p 0.5d0))
  (setf p (coerce p 'double-float))
  (assert (<= 0 p 1))
  (lambda ()
    (record-span :boolean)
    (record-span :bool)
    (let* ((forced (or (= p 1) (= p 0)))
           (x (next-choice
               (lambda (y) (and (typep y 'boolean) (or (not forced) (eq y (= p 1)))))
               (lambda (s)
                 (or (= p 1) (and s (not forced)
                                  (< (word (source-rng s)) (truncate (* p (pow2 64)))))))
               (lambda () (plusp p)))))
      (push (list :type "boolean" :value x :was-forced forced :constraints (list :p p))
            (trial-nodes *trial*))
      x)))

(defun tuples (parts &key (label (gensym)))
  "Generate a vector with one value from each generator in PARTS."
  (grouped label (lambda () (map 'vector #'funcall parts))))

(defun one-of (parts &key (label (gensym)))
  "Select a generator by index and run it."
  (assert (plusp (length parts)))
  (grouped label (lambda () (funcall (elt parts (integer-choice 0 (1- (length parts))))))))

(defun vectors (element minimum maximum &key (label (gensym)))
  "Generate a vector with inclusive length bounds from a nullary generator."
  (check-type minimum (integer 0 *))
  (check-type maximum (integer 0 *))
  (assert (<= minimum maximum))
  (let* ((gap (min (max minimum 5) (/ (- maximum minimum) 2d0)))
         (p (- 1d0 (/ 1d0 (+ 2d0 gap))))
         (cutoff (max 1 (min 255 (truncate (* 256 (- 1d0 p)))))))
    (labels ((more (i)
               (when (= minimum maximum) (return-from more (< i maximum)))
               ;; Structural choices use a low byte and have no mutation spans.
               (let* ((required (< i minimum))
                      (forced (or required (= i maximum)))
                      (x (next-choice
                          (lambda (y) (and (typep y 'boolean) (or (not forced) (eq y required))))
                          (lambda (source)
                            (or required (and source (not forced)
                                              (>= (logand 255 (word (source-rng source))) cutoff))))
                          (lambda () (< i maximum)))))
                 (push (list :type "boolean" :value x :was-forced forced :constraints (list :p p))
                       (trial-nodes *trial*))
                 x)))
      (grouped label
               (lambda ()
                 (coerce (loop for i from 0 while (more i) collect (funcall element)) 'vector))))))

(defun map-generator (fn generator)
  (lambda () (record-span :mapped) (funcall fn (funcall generator))))

(defun mutate (root nodes groups seen)
  (let* ((group (pick root groups))
         (i (pick root group))
         (j (pick root (remove i group)))
         (left (if (< (car i) (car j)) i j))
         (right (if (eq left i) j i))
         (a (car left)) (b (cdr left)) (c (car right)) (d (cdr right)))
    (when (and (< a b) (< c d)
               (equal (getf (nth a nodes) :constraints) (getf (nth c nodes) :constraints)))
      (let* ((values (loop for node in nodes collect (getf node :value)))
             (prefix
               (if (<= d b)
                   (append (subseq values 0 c) (nthcdr a values))
                   (let ((copy (if (logbitp 63 (word root))
                                   (subseq values a b) (subseq values c d))))
                     (append (subseq values 0 a) copy (subseq values b c) copy (nthcdr d values))))))
        (unless (gethash prefix seen) prefix)))))

(defun invoke (property source prefix phase observe &optional eligible prefix-ok)
  (let* ((*exit* (gensym))
         (*trial* (make-trial :source source :tape prefix
                              :mode (if (eq phase :generate) :generate :replay)))
         (verdict (catch *exit* (funcall property) :pass)))
    (when (and (not prefix-ok) (not (eq phase :generate)) (trial-tape *trial*)) (error "Unused tape"))
    (setf (trial-draws *trial*) (nreverse (trial-draws *trial*))
          (trial-nodes *trial*) (nreverse (trial-nodes *trial*)))
    (when observe
      (funcall observe
               (append (list :phase (string-downcase phase) :verdict (string-downcase verdict)
                             :draws (coerce (trial-draws *trial*) 'vector)
                             :choice-nodes (if (eq phase :unreported) :null
                                               (coerce (trial-nodes *trial*) 'vector)))
                       (when (eq phase :shrink)
                         (list :accepted (and eligible (eq verdict :fail)))))))
    (values verdict *trial*)))

(defun confirm (property tape phase observe)
  (multiple-value-bind (verdict trial) (invoke property nil tape phase observe)
    (unless (eq verdict :fail) (error "Failure did not reproduce"))
    trial))

(defun replay (property blob &key observe)
  ;; A shorter program consumes just its prefix, including the empty prefix.
  (multiple-value-bind (verdict final)
      (invoke property nil (decode-tape blob) :final observe nil t)
    (unless (eq verdict :fail) (error "Failure did not reproduce"))
    (let ((used (loop for node in (trial-nodes final) collect (getf node :value))))
      (make-failure :blob (encode-tape used) :values (trial-draws final)))))

(defun shrink-failure (property nodes observe)
  (let* ((tape (loop for node in nodes collect (getf node :value))) (x (car tape)))
    (dotimes (i 5) (confirm property tape :unreported observe))
    (unless (and (= (length tape) 1) (integerp x))
      (error "Unsupported shrink shape"))
    (let* ((bounds (getf (first nodes) :constraints)) (lo (getf bounds :min-value))
           (best (shrink-integer
                  lo (getf bounds :max-value) x
                  (lambda (n lower)
                    (let ((eligible (and lower (not (and (= lo 0) (<= x 10) (zerop n))))))
                      (eq :fail (invoke property nil (list n) :shrink observe eligible))))))
           (final (confirm property (list best) :final observe)))
      (make-failure :blob (encode-tape (list best)) :values (trial-draws final)))))

(defun check (property &key (seed 0) (test-cases 100) observe suppress-filter)
  "Run a nullary property. Use DRAW, ASSUME and FAIL in the callback."
  (check-type seed (unsigned-byte 64))
  (check-type test-cases (integer 1 *))
  (let ((root (root seed)) (valid 0) (invalid 0) (tries 0)
        (seen (make-hash-table :test 'equal)) previous groups)
    (loop until (= valid test-cases)
          for prefix = (loop while (plusp tries) do (decf tries)
                             thereis (mutate root previous groups seen))
          for source = (unless (and (zerop (+ valid invalid)) (> test-cases 1)) (child root))
          do (multiple-value-bind (verdict trial) (invoke property source prefix :generate observe)
               (let ((nodes (trial-nodes trial)))
                 (ecase verdict
                   (:pass
                    (unless nodes (return :pass))
                    (incf valid)
                    (setf (gethash (loop for node in nodes collect (getf node :value)) seen) t)
                    (when (and (>= valid 10) (null prefix))
                      (setf groups (loop for entry in (reverse (trial-spans trial))
                                         when (cddr entry) collect (sort (copy-list (cdr entry)) #'< :key #'car))
                            previous nodes tries (if groups 5 0))))
                   (:fail (return (shrink-failure property nodes observe)))
                   (:reject
                    (incf invalid)
                    (when (and (not suppress-filter) (< valid 10) (>= invalid 50))
                      (return :health-check))
                    (when (> invalid (+ 458 (* 100 valid)))
                      (return (if (zerop valid) :unsatisfiable :pass)))))))
          finally (return :pass))))
