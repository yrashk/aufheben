(in-package #:aufheben)

(defstruct failure blob values)
(defstruct trial source tape mode nodes draws spans vector-bounds counted owner (depth 0) child-spans)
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
    (pushnew (cons i (if empty i (1+ i))) (cdr (span-group label)) :test #'equal)
    (when (trial-owner *trial*)
      (let ((id (ecase label
                  (:integer "12151622342271564127") (:int "4292566895643532246")
                  (:boolean "11831254163728645249") (:bool "14264759746430117512"))))
        (push (vector id i i nil) (trial-child-spans *trial*))))))

(defun grouped (label generator)
  ;; Register at entry so the parent precedes its children in the group order.
  (lambda ()
    (let ((group (span-group label)) (start (length (trial-nodes *trial*))))
      (unwind-protect (funcall generator)
        (pushnew (cons start (length (trial-nodes *trial*))) (cdr group) :test #'equal)))))

(defun ensure-current (stream)
  (unless (or (eq stream *trial*) (eq (trial-owner stream) *exit*))
    (error "Child stream belongs to a different trial"))
  stream)

(defun draw (generator &optional (stream *trial*))
  "Draw on the parent or a child. Keep callback order separate from tape order."
  (let ((x (let ((*trial* (ensure-current stream))) (funcall generator))))
    (when (trial-owner stream)
      (let ((end (length (trial-nodes stream))))
        (loop for span in (trial-child-spans stream) while (= (aref span 1) (aref span 2))
              do (setf (aref span 2) end))))
    (push x (trial-draws *trial*))
    x))

(defun next-choice (valid sample repair)
  (let ((tape (trial-tape *trial*)))
    (cond (tape
           (let ((x (pop (trial-tape *trial*))))
             (cond ((funcall valid x) x)
                   ((eq :shrink (trial-mode *trial*)) (throw *exit* :interrupted))
                   ((eq :replay (trial-mode *trial*)) (error "Incompatible choice"))
                   (t (funcall repair)))))
          ((eq :shrink (trial-mode *trial*)) (throw *exit* :interrupted))
          ((eq :replay (trial-mode *trial*)) (error "Tape ended early"))
          (t (funcall sample (trial-source *trial*))))))

(defun clone-stream (&optional (parent *trial*))
  "Start an independent stream from PARENT. Its lifetime is one callback."
  (ensure-current parent)
  (when (>= (trial-depth parent) 100) (error "Clone nesting too deep"))
  (let* ((*trial* parent)
         (prefix (next-choice (lambda (x) (and (consp x) (eq (car x) :clone)))
                              (constantly nil) (constantly nil)))
         (source (trial-source parent))
         ;; Clones reuse the case distributions without drawing new weights.
         (stream (make-trial :owner *exit* :mode (trial-mode parent)
                             :depth (1+ (trial-depth parent)) :tape (cdr prefix)
                             :source (when source
                                       (let ((copy (copy-source source)))
                                         (setf (source-rng copy)
                                               (coerce (loop repeat 4 collect (word (source-rng source))) 'vector))
                                         copy)))))
    (push (list :type "clone" :value stream :was-forced nil) (trial-nodes parent))
    stream))

(defun finish-nodes (trial)
  ;; Freeze child records only after all interleaved draws have finished.
  (loop for node in (nreverse (trial-nodes trial))
        for x = (getf node :value)
        collect (if (trial-p x)
                    (list :type "clone" :value (coerce (finish-nodes x) 'vector)
                          :was-forced nil :constraints
                          (list :spans (coerce (nreverse (trial-child-spans x)) 'vector)))
                    node)))

(defun node-tape (nodes)
  (map 'list (lambda (node)
               (let ((x (getf node :value)))
                 (if (equal "clone" (getf node :type)) (cons :clone (node-tape x)) x)))
       nodes))

(defun integer-choice (lo hi &optional dependent)
  (record-span :int)
  (raw-integer-choice lo hi dependent))

(defun raw-integer-choice (lo hi &optional dependent)
  ;; Internal components retain their nodes without introducing copyable
  ;; integer spans. A generator may still group the entire compound value.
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

(defun boolean-choice (p &optional (forced (or (= p 1) (= p 0))) decision)
  (record-span :bool)
  (let ((x (next-choice
            (lambda (y) (and (typep y 'boolean) (or (not forced) (eq y (= p 1)))))
            (lambda (s)
              (cond (forced (= p 1)) ((not s) nil) (decision (funcall decision))
                    (t (< (word (source-rng s)) (truncate (* p (pow2 64)))))))
            (lambda () (or (not forced) (= p 1))))))
    (push (list :type "boolean" :value x :was-forced forced :constraints (list :p p))
          (trial-nodes *trial*))
    x))

(defun booleans (&optional (p 0.5d0))
  (setf p (coerce p 'double-float))
  (assert (<= 0 p 1))
  (lambda ()
    (record-span :boolean)
    (boolean-choice p)))

(defun tuples (parts &key (label (gensym)))
  "Generate a vector with one value from each generator in PARTS."
  (grouped label (lambda () (map 'vector #'funcall parts))))

(defun one-of (parts &key (label (gensym)))
  "Select a generator by index and run it."
  (assert (plusp (length parts)))
  (grouped label (lambda () (funcall (elt parts (integer-choice 0 (1- (length parts))))))))

(defun continuation (minimum maximum)
  (check-type minimum (integer 0 *))
  (check-type maximum (integer 0 *))
  (assert (<= minimum maximum))
  (let* ((gap (min (max minimum 5) (/ (- maximum minimum) 2d0)))
         (p (- 1d0 (/ 1d0 (+ 2d0 gap))))
         (cutoff (max 1 (min 255 (truncate (* 256 (- 1d0 p)))))))
    (lambda (i &optional stop)
      (cond ((and stop (< i minimum)) (throw *exit* :interrupted))
            ((= minimum maximum) (< i maximum))
            (t
             ;; Structural choices use a low byte and have no mutation spans.
             (let* ((required (< i minimum))
                    (forced (or required stop (= i maximum)))
                    ;; Replay consumes a forced slot regardless of its
                    ;; type. At maximum length even an absent stop is valid.
                    (x (if (and forced (eq :replay (trial-mode *trial*)))
                           (progn (pop (trial-tape *trial*)) required)
                           (next-choice
                            (lambda (y) (and (typep y 'boolean) (or (not forced) (eq y required))))
                            (lambda (source)
                              (or required (and source (not forced)
                                                (>= (logand 255 (word (source-rng source))) cutoff))))
                            (lambda () (not (or stop (= i maximum))))))))
               (push (list :type "boolean" :value x :was-forced forced :constraints (list :p p))
                     (trial-nodes *trial*))
               x))))))

(defun vectors (element minimum maximum &key unique (label (gensym)))
  "Generate a bounded vector. UNIQUE discards repeats using EQUAL."
  (let ((more (continuation minimum maximum)))
    (grouped label
             (lambda ()
               (when (and (not unique) (null (trial-nodes *trial*)))
                 (setf (trial-vector-bounds *trial*) (cons minimum maximum)))
               (loop with seen = (when unique (make-hash-table :test 'equal))
                     with n = 0 with retries = 0
                     while (funcall more n (> retries (max 3 (* 2 n))))
                     for x = (funcall element)
                     if (and seen (gethash x seen)) do (incf retries)
                     else collect x into xs and do
                       (incf n)
                       (when seen (setf (gethash x seen) t))
                     finally (return (coerce xs 'vector)))))))

(defun filtered (predicate element)
  "Keep the first matching draw. Three misses interrupt the current case."
  (let ((attempt (grouped :attempt element)))
    (lambda ()
      (loop repeat 3 for x = (funcall attempt)
            when (funcall predicate x) return x
            finally (throw *exit* :interrupted)))))

(defun bind-generator (element next)
  "Use the first draw to construct the next generator."
  (lambda () (funcall (funcall next (funcall element)))))

(defun selections (population minimum maximum &key ordered values)
  "Sample positions without replacement, optionally drawing a value for each key."
  (let* ((n (length population))
         (more (continuation minimum (min n maximum))))
    (lambda ()
      (loop with remaining = (loop for i below n collect i)
            with table = (when values (make-hash-table :test 'equal))
            for size downfrom n above 0
            while (funcall more (- n size))
            for i = (nth (integer-choice 0 (1- size)) remaining)
            do (setf remaining (delete i remaining))
            if table do (setf (gethash (elt population i) table) (funcall values))
            else collect i into indices
            finally (return (or table (map 'vector (lambda (i) (elt population i))
                                           (if ordered (sort indices #'<) indices))))))))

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
      (let* ((values (node-tape nodes))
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
                              :mode (case phase ((:generate :shrink) phase) (otherwise :replay))))
         (verdict (catch *exit* (funcall property) :pass)))
    (when (and (not prefix-ok) (not (eq phase :generate)) (trial-tape *trial*)) (error "Unused tape"))
    (setf (trial-draws *trial*) (nreverse (trial-draws *trial*))
          (trial-nodes *trial*) (finish-nodes *trial*))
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

(defun replay-trial (property blob observe)
  ;; A shorter program consumes just its prefix, including the empty prefix.
  (multiple-value-bind (verdict final)
      (invoke property nil (decode-tape blob) :final observe nil t)
    (let ((used (node-tape (trial-nodes final))))
      (values (encode-tape used) verdict final))))

(defun replay (property blob &key observe)
  (multiple-value-bind (used verdict final) (replay-trial property blob observe)
    (unless (eq verdict :fail) (error "Failure did not reproduce"))
    (make-failure :blob used :values (trial-draws final))))

(load (merge-pathnames "counted.lisp" *load-truename*))

(defun shrink-failure (property trial observe root shrink)
  (let* ((nodes (trial-nodes trial))
         (tape (node-tape nodes))
         (sizes (trial-vector-bounds trial))
         (element (getf (second nodes) :constraints))
         (x (car tape)) (bounds (getf (first nodes) :constraints))
         (lo (getf bounds :min-value)) (hi (getf bounds :max-value)))
    (dotimes (i (if shrink 5 4)) (confirm property tape :unreported observe))
    (flet ((evaluate (xs eligible)
             (eq :fail (invoke property nil xs :shrink observe eligible))))
      (let* ((best
               (cond
                 ((not shrink) tape)
                 ((and (consp x) (eq (car x) :clone)) (shrink-child nodes #'evaluate))
                 ((trial-counted trial) (shrink-counted property trial root observe))
                 ((and sizes (< (car sizes) (cdr sizes))
                       ;; A single integer vector consumes the entire tape.
                       (loop for (flag item . tail) on nodes by #'cddr
                             always (and (equal "boolean" (getf flag :type))
                                         (if (getf flag :value)
                                             (and item tail (equal "integer" (getf item :type))
                                                  (eql 0 (getf element :min-value))
                                                  (equal element (getf item :constraints)))
                                             (null item)))))
                  (shrink-vector root (car sizes) (cdr sizes)
                                 (getf element :max-value 0) tape #'evaluate))
                 ((and (equal (trial-vector-bounds trial) '(2 . 2))
                       (= (length tape) 2) (every #'integerp tape) (eql lo 0)
                       (equal bounds (getf (second nodes) :constraints)))
                  (shrink-pair hi tape #'evaluate))
                 ((and (= (length tape) 1) (integerp x))
                  (list (shrink-integer
                         lo hi x
                         (lambda (n lower)
                           (evaluate (list n) (and lower (not (and (= lo 0) (<= x 10) (zerop n)))))))))
                 ;; Preserve standalone byte or scalar choices without minimizing.
                 ((and (= (length tape) 1)
                       (or (stringp x) (typep x 'double-float) (typep x '(vector (unsigned-byte 8))))) tape)
                 (t (error "Unsupported shrink shape"))))
             (final (confirm property best :final observe)))
        (make-failure :blob (encode-tape best) :values (trial-draws final))))))

(defun check (property &key (seed 0) (test-cases 100) observe suppress-filter (shrink t))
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
                 (setf (gethash (node-tape nodes) seen) t)
                 (ecase verdict
                   (:pass
                    (unless nodes (return :pass))
                    (incf valid)
                    (when (and (>= valid 10) (null prefix))
                      (setf groups (loop for entry in (reverse (trial-spans trial))
                                         when (cddr entry) collect (sort (copy-list (cdr entry)) #'< :key #'car))
                            previous nodes tries (if groups 5 0))))
                   (:fail (return (shrink-failure property trial observe root shrink)))
                   ((:reject :interrupted)
                    (incf invalid)
                    (when (and (not suppress-filter) (< valid 10) (>= invalid 50))
                      (return :health-check))
                    (when (> invalid (+ 458 (* 100 valid)))
                      (return (if (zerop valid) :unsatisfiable :pass)))))))
          finally (return :pass))))
