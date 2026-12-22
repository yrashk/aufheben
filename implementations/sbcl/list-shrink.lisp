(in-package #:aufheben)

;; Complete variable vectors have one more marker than element. A cut can
;; leave either the next element or its marker missing.
(defun vector-tape (xs &optional continuing)
  (nconc (loop for x in xs append (list t x)) (list continuing)))

(defun vector-precedes-p (xs ys)
  (if (= (length xs) (length ys))
      (loop for x in xs for y in ys unless (= x y) return (< x y))
      (< (length xs) (length ys))))

(defun without-span (xs i n)
  (append (subseq xs 0 i) (nthcdr (+ i n) xs)))

(defun active-choice-p (x)
  (and x (not (eql 0 x))))

;; A repeated window permits removing the choices between its starts.
;; Use the preceding occurrence of each window and try later cuts first.
(defun repeat-cuts (ts minimum maximum)
  (let ((cuts nil) (n (length ts)))
    (flet ((forced (i) (and (evenp i) (or (< i (* 2 minimum)) (= i (* 2 maximum))))))
      (loop for width downfrom 4 to 1
            for last-at = (make-hash-table :test #'equal) do
        (loop for i from 0 to (- n width)
              for window = (subseq ts i (+ i width))
              for prev = (gethash window last-at) do
                (when (and prev (>= (- i prev) 2)
                           (loop for k below width always (eq (forced (+ prev k)) (forced (+ i k)))))
                  (pushnew (cons prev i) cuts :test #'equal))
                (setf (gethash window last-at) i))))
    (sort cuts (lambda (a b) (if (= (car a) (car b)) (> (cdr a) (cdr b)) (> (car a) (car b)))))))

(defun probe-vector-chunks (current minimum maximum raw)
  (let* ((ts (vector-tape (funcall current))) (n (length ts)))
    (dolist (k '(5 4 3 2 1))
      (loop for i from 0 to (- n k) do (funcall raw (without-span ts i k))))
    (loop for k downfrom (min 8 (1- n)) to 1 do
      (loop for i downfrom (- n k 1) to 0
            for shorter = (without-span ts i k) do
              (funcall raw shorter)
              (when (and (plusp i) (active-choice-p (nth (1- i) shorter)))
                (let ((v (nth (1- i) shorter)))
                  (setf (nth (1- i) shorter) (unless (eq v t) (1- v)))
                  (funcall raw shorter)))))
    (dolist (cut (repeat-cuts ts minimum maximum))
      (funcall raw (without-span ts (car cut) (- (cdr cut) (car cut))))))
  (let* ((xs (funcall current)) (ts (vector-tape xs)) (n (length ts)))
    (loop for k = n then (floor k 2) while (plusp k) do
      (loop with i = 0 while (<= (+ i k) n) do
        (if (not (active-choice-p (nth i ts))) (incf i)
            (progn
              (unless (or (and (= (+ i k) n) (= (length xs) maximum))
                          (loop for j below minimum thereis (<= i (* 2 j) (+ i k -1))))
                (funcall raw (loop for x in ts for j from 0
                                  collect (if (<= i j (+ i k -1)) (when (oddp j) 0) x))))
              (incf i k)))))))

(defun redistribute-vector (current hi maximum attempt raw)
  (let* ((n (length (funcall current)))
         (coordinated (> (reduce #'+ (funcall current)) hi)))
    (labels ((value (i) (nth i (funcall current)))
             (two (i x j y)
               (when (<= y hi)
                 (let ((xs (copy-list (funcall current))))
                   (setf (nth i xs) x (nth j xs) y)
                   (funcall attempt xs))))
             (extend-cut (xs)
               (dotimes (k 3) (funcall raw (vector-tape xs t)))))
      ;; Move mass right, from the closest pairs outwards.
      (loop for old = (funcall current) do
        (loop for gap from 1 below (min n 8) do
          (loop for i downfrom (- n gap 1) to 0 for j = (+ i gap)
                for total = (+ (value i) (value j)) do
                  (when (and (not (two i 0 j total)) coordinated)
                    (bisect 0 (value i) (lambda (v) (not (two i v j (- total v))))))))
        until (eq old (funcall current)))
      (when coordinated
        (dotimes (i n)
          (loop for j from (1+ i) below (min n (+ i 4))
                for x = (value i) for y = (value j) do
                  (explore (lambda (k) (and (<= k (min x y)) (two i (- x k) j (- y k))))))))
      (when (and (< 1 n maximum) (funcall attempt (butlast (funcall current))))
        (return-from redistribute-vector))
      (unless coordinated
        (loop for i from 1 below n
              when (funcall attempt (subseq (funcall current) 0 i)) do (return-from redistribute-vector))
        (dolist (x (remove-duplicates (list 0 (1- (value (1- n))))))
          (when (>= x 0)
            (let ((xs (append (butlast (funcall current)) (list x))))
              (funcall attempt xs)
              (when (< n maximum) (extend-cut xs)))))
        (return-from redistribute-vector))
      ;; In this pass gaps count both the marker and the element.
      (dolist (gap '(1 2 3))
        (dotimes (i n)
          (when (and (= gap 1) (funcall attempt (subseq (funcall current) 0 i)))
            (return-from redistribute-vector))
          (let ((a (value i)))
            (when (plusp a)
              (dolist (v (remove-duplicates (list 0 (1- a))))
                (if (= gap 2)
                    (when (< (1+ i) n)
                      (let* ((j (1+ i)) (b (value j)))
                        (unless (some (lambda (d) (two i v j (+ b d))) '(1 2 4))
                          (loop for k = 1 then (* k 2) while (<= k (min 128 hi)) do
                            (two i v j (1- k)) (two i v j k))
                          (two i v j hi))))
                    (let ((xs (copy-list (funcall current))) (size (+ i (if (= gap 1) 1 2))))
                      (setf (nth i xs) v)
                      (when (= gap 1) (funcall attempt xs))
                      (when (and (< size n) (funcall attempt (subseq xs 0 size)))
                        (return-from redistribute-vector))
                      (when (and (= size n) (< n maximum)) (extend-cut xs))))))))))))

(defun shrink-vector (root minimum maximum hi initial evaluate)
  (let* ((best (loop for tail on initial by #'cddr while (cdr tail) collect (second tail)))
         (seen (make-hash-table :test #'equal)) (wins 0)
         (checkpoint best) changed partials)
    (setf (gethash best seen) t)
    (labels
        ((current () best)
         (value (i) (nth i best))
         (attempt (xs &optional (mode :reduce))
           (when (and (< wins 500) (>= (length xs) minimum)
                      (every (lambda (x) (<= 0 x hi)) xs))
             (let* ((better (vector-precedes-p xs best)) (eligible (and better (not (eq mode :inspect)))))
               (when (or better (not (eq mode :reduce)))
                 (when (or (eq mode :extend) (not (nth-value 1 (gethash xs seen))))
                   (when (eq mode :probe) (child root))
                   (setf (gethash xs seen) (funcall evaluate (vector-tape xs) eligible)))
                 (when (and eligible (gethash xs seen))
                   (incf wins)
                   (setf best xs)
                   (if (= (length best) (length checkpoint))
                       (loop for x in best for y in checkpoint for i from 0
                             unless (= x y) do (pushnew i changed))
                       (setf changed nil))
                   t)))))
         (put (i x &optional (mode :reduce))
           (or (= x (value i))
               (let ((xs (copy-list best)))
                 (setf (nth i xs) x)
                 (attempt xs mode))))
         (raw (ts)
           ;; Reinterpret a cut in the type of the destination choice.
           (let (xs)
             (loop for x in ts for i from 0 do
               (cond ((oddp i) (push (case x ((t) 1) ((nil) 0) (otherwise x)) xs))
                     ((and (>= (floor i 2) minimum) (not (active-choice-p x)))
                      (return-from raw (attempt (nreverse xs))))))
             (let* ((path (vector-tape (nreverse xs) t))
                    (partial (if (oddp (length ts)) path (butlast path)))
                    (n (length partial)))
               ;; Exhaustion predicts strict prefixes, not an identical cut.
               (unless (or (loop for known being the hash-keys of seen
                                 thereis (and (>= (1+ (* 2 (length known))) n)
                                              (equal partial (subseq (vector-tape known) 0 n))))
                           (loop for known in partials
                                 thereis (and (> (length known) n) (equal partial (subseq known 0 n)))))
                 (pushnew partial partials :test #'equal)
                 (funcall evaluate partial nil)))))
         (delete-spans ()
           (loop for old = best do
             (loop with previous = nil for k from 0 while (< k (* 2 (length best)))
                   for i = (floor k 2) for xs = (without-span best i 1) do
                     (cond ((>= (length xs) minimum) (attempt xs))
                           ((not (eql previous i)) (setf previous i) (raw (vector-tape xs)))))
             until (eq old best)))
         (offset ()
           (let ((active (remove-if-not (lambda (i) (plusp (value i))) changed)) (base best))
             (when (cdr active)
               (let ((limit (reduce #'min active :key #'value)))
                 (explore (lambda (k)
                            (and (<= k limit)
                                 (attempt (loop for x in base for i from 0
                                                collect (if (member i active) (- x k) x)))))))
               (setf changed nil checkpoint best))))
         (binary ()
           (loop for old = best do
             (dotimes (i (length best))
               (minimize-magnitude (lambda () (value i))
                                   (lambda (x) (when (put i x) (offset) t))
                                   (lambda (x) (put i x))))
             until (eq old best)))
         (group (places)
           (flet ((change (v)
                    (and (>= v 0)
                         (attempt (loop for x in best for i from 0 collect (if (member i places) v x))))))
             (change 0)
             (let ((v (value (car places)))) (explore (lambda (k) (change (ash v (- k))))))
             (dolist (d '(2 1))
               (explore (lambda (k) (change (- (value (car places)) (* d k))))))))
         (duplicates ()
           (when (cdr best)
             (attempt nil)
             (loop for old = best do
               (dolist (x (remove-duplicates old :from-end t))
                 (let ((places (loop for y in old for i from 0 when (= x y) collect i)))
                   (when (and (plusp x) (cdr places))
                     (group places)
                     (when (<= 3 (length places) 8)
                       (loop for skip in places while (every (lambda (i) (= (value i) x)) places)
                             do (group (remove skip places)))))))
               until (eq old best))))
         (probe ()
           (dotimes (i (length best))
             (put i (1+ (value i)) :probe)
             (put i hi :probe))
           (when (< 0 (length best) maximum)
             (let* ((rng (child root)) (xs best)
                    (gap (min (max minimum 5) (/ (- maximum minimum) 2d0)))
                    (cutoff (max 1 (min 255 (truncate (* 256 (/ 1d0 (+ 2d0 gap))))))))
               (loop repeat 8 do
                 (setf xs (append xs (list (sample-integer rng 0 hi))))
                 (when (or (= (length xs) maximum) (< (logand 255 (word (source-rng rng))) cutoff))
                   (attempt xs :extend)
                   (return))
                 finally (funcall evaluate (vector-tape xs t) nil))))
           (dotimes (i (length best))
             (loop for d from 1 to 5 do
               (put i (+ (value i) d) :inspect)
               (put i (- (value i) d) :inspect)))))
      (loop for x in best for i from 0 when (<= x 10) do (put i 0 :inspect))
      (loop with early = nil with after-delete = nil with groups-first = nil
            for original = best for size = (length best) do
        (when early (binary))
        (if groups-first
            (progn (duplicates) (delete-spans) (setf groups-first (= size (length best))))
            (progn (delete-spans)
                   (let ((before best))
                     (duplicates)
                     (setf groups-first (and (= size (length best)) (not (eq before best)))))))
        (when after-delete (binary))
        (when (plusp minimum) (attempt (make-list minimum :initial-element 0)))
        (loop for old = best do
          (dotimes (i (length best)) (put i 0))
          until (eq old best))
        (when (cdr best)
          (attempt (sort (copy-list best) #'<))
          (probe-vector-chunks #'current minimum maximum #'raw))
        (let ((before best))
          (unless (or early after-delete) (binary))
          (setf early (and (= size (length best)) (cdr best) (not (eq before best)))
                after-delete (and (> size minimum 1) (= minimum (length best)) (not (eq before best)))))
        (loop for old = best do
          (dotimes (i (length best))
            (bisect 0 (value i) (lambda (v) (not (put i v)))))
          until (eq old best))
        (offset)
        (when best (redistribute-vector #'current hi maximum #'attempt #'raw))
        (probe)
        (when (eq original best) (return (vector-tape best)))))))
