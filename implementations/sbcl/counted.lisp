(in-package #:aufheben)

(defun count-limit (maximum sized n)
  (if sized (floor maximum (max 1 n)) maximum))

(defun draw-counted (maximum &key sized)
  "Draw a count followed by that many integers. Return the count and a vector.
SIZED divides the upper bound by the count. Shrinking assumes the verdict
depends only on the count and that this is the entire sequence of draws."
  (check-type maximum (integer 0 *))
  (when (trial-nodes *trial*) (error "Counted draw must start the case"))
  (setf (trial-counted *trial*) (cons maximum sized))
  (let* ((n (draw (integers 0 maximum)))
         (element (integers 0 (count-limit maximum sized n))))
    (values n (coerce (loop repeat n collect (draw element)) 'vector))))

(defun count-zeros (n)
  (cons n (make-list n :initial-element 0)))

(defun counted-many (best bound seen attempt)
  ;; Remember complete attempts and incomplete prefixes separately by length.
  (let ((size (first best)))
    (flet ((try (xs &optional eligible) (funcall attempt xs eligible))
           (bisect (fn)
             (loop for k = (floor size 2) then (max (1+ k) (floor (+ size k) 2))
                   while (< k size) do (funcall fn k))))
      (loop for i from 1 to size do
        (let ((xs (copy-list best))) (setf (nth i xs) 0) (try xs)))
      (loop for prior = best do
        (loop for x in (remove-duplicates prior :from-end t)
              when (and (plusp x) (> (count x best) 1)) do
                (when (= x size)
                  (dolist (k (list (floor size 2) (- size 2) (1- size)))
                    (try (substitute k size (subseq best 0 (1+ k))))))
                (when (> (count x (cdr best)) 1)
                  (setf best (cons size (substitute 0 x (rest best))))
                  (try best t)))
        until (equal prior best))
      (loop for i from 1 to size do
        (setf best (copy-list best) (nth i best) 0)
        (try best t))
      (loop for i from (max 1 (- size 8)) below size
            for prefix = (subseq (count-zeros (1- size)) 0 (1+ i))
            unless (loop for key being the hash-keys of seen
                         thereis (and (> (length key) i)
                                      (equal prefix (subseq key 0 (1+ i)))))
              do (try prefix))
      (dolist (k (list 1 (- size (pow2 (1- (integer-length size))))
                       (floor size 2) (floor size 3) (floor size 5)
                       (floor size 7) (floor size 10) (- size 2) (1- size)))
        (when (plusp k) (try (count-zeros k))))
      (bisect (lambda (k) (try (count-zeros k))))
      (loop for i from 1 below (min size 8) do
        (bisect (lambda (k)
                  (when (and (<= i k) (<= (- size k) bound))
                    (let ((xs (count-zeros k)))
                      (setf (nth i xs) (- size k)) (try xs))))))
      (loop for i from 1 below (min size 4) do
        (dolist (x (list 2 4 3 7 8 bound))
          (when (<= x bound)
            (let ((xs (count-zeros (1- size))))
              (setf (nth i xs) x) (try xs))))))))

(defun counted-sweep (size maximum sized bound changed initial seen probe base)
  (flet ((elements (values extra)
           (loop for i from 1 to size do
             (dolist (x values)
               (let ((xs (count-zeros size)))
                 (setf (nth i xs) x)
                 (unless (gethash xs seen) (funcall probe xs extra)))))))
    (loop repeat (if changed 2 1) do
      (dolist (k (remove-duplicates (list (1+ size) maximum)))
        (when (< size k (1+ maximum))
          (funcall probe (cons k (make-list size :initial-element base)) 16)))
      (elements (list (min (1+ base) bound) bound) 16)
      (loop repeat 6 do
        (loop for delta from 1 to 5 for up = (+ size delta) for down = (- size delta) do
          (when (<= up maximum)
            (when (and (/= up (1+ size)) (/= up maximum) (or (/= up initial) changed))
              (funcall probe (cons up (make-list size :initial-element base))))
            (when (/= bound (count-limit maximum sized up))
              (loop repeat 5 do (funcall probe (list up) size))))
          (when (and (>= size 3) (plusp down))
            (let ((xs (count-zeros down)))
              (unless (gethash xs seen) (funcall probe xs)))))
        (elements (loop for i from (1+ base) to (min (+ base 5) bound) collect i) 0)))))

(defun shrink-counted (property trial root observe)
  (let* ((xs (trial-draws trial)) (n (car xs))
         (maximum (car (trial-counted trial))) (sized (cdr (trial-counted trial)))
         (seen (make-hash-table :test 'equal)))
    (unless (= n (length (cdr xs))) (error "Extra draws after counted sequence"))
    (labels ((limit (k) (count-limit maximum sized k))
             (probe (prefix &optional (extra 0) eligible)
               ;; Spawn even if the prefix already covers the draw. A limited
               ;; suffix can leave the callback interrupted at the next draw.
               (let* ((source (when (plusp extra) (child root)))
                      (k (first prefix))
                      (tape (append prefix
                                    (loop repeat (min extra (- k (length (rest prefix))))
                                          collect (sample-integer source 0 (limit k))))))
                 (setf (gethash tape seen) t)
                 (eq :fail (invoke property nil tape :shrink observe eligible))))
             (attempt (tape &optional eligible)
               (unless (gethash tape seen) (probe tape 0 eligible)))
             (smaller (k) (cons k (subseq xs 1 (1+ k)))))
      (setf (gethash xs seen) t)
      ;; The coarse pass observes but does not accept changes to small values.
      (when (> n 10)
        (loop for x in xs for i from 0 when (<= 1 x 10) do
          (let ((copy (copy-list xs))) (setf (nth i copy) 0) (probe copy)))
        (let ((best xs))
          (loop for x in (remove-duplicates xs :from-end t)
                when (and (plusp x) (> (count x xs) 1)) do
                  (when (= x n) (return))
                  (setf best (substitute 0 x best))
                  (probe best 0 t))))
      (when (or (zerop n) (probe '(0) 0 (> n 10)))
        (loop repeat (if (> n 10) 2 1) do
          (when (plusp maximum)
            (probe '(1) 16)
            (when (> maximum 1) (probe (list maximum) 16)))
          (loop repeat 6 do
            (loop for k from 2 below (min maximum 6)
                  unless (= k n) do (probe (list k)))))
        (return-from shrink-counted '(0)))
      (when (> maximum 10) (error "Unsupported positive counted minimum"))
      ;; Discover the first failing count from the actual callbacks.
      (let* ((size (loop for k from 1 below n
                         when (probe (smaller k) 0 t) return k
                         do (loop repeat 3 do (probe (list k) 16))
                         finally (return n)))
             (best (smaller size)) (bound (limit size))
             (changed (some #'plusp (rest best)))
             (base 0))
        (case size
          (1 (when (and changed (not (probe '(1 0))))
               (let ((price (second best)))
                 (when (> price 1)
                   ;; Both deletion attempts run out of choices unless
                   ;; the old count already predicts their outcome.
                   (unless (= price n)
                     (loop repeat 2 do (probe (list price))))
                   (unless (probe '(1 1) 0 t) (error "Expected one failing unit")))
                 (setf base 1 changed (> price 1))))
             (clrhash seen)
             (setf (gethash best seen) t))
          (2 (let ((a (second xs)) (b (third xs)))
               (when (plusp a) (probe (list 2 0 b)))
               (when (plusp b) (probe (list 2 a 0)))
               (when (= a 2) (attempt '(1 1)))
               (when (and (plusp a) (plusp b)) (probe '(2 0 0) 0 t))
               (dolist (x (list 0 1 2 4 3 7 8 bound))
                 (when (<= x bound) (attempt (list 1 x))))))
          (otherwise
           (counted-many best bound seen #'attempt)))
        (counted-sweep size maximum sized bound changed n seen #'probe base)
        (if (zerop base) (count-zeros size) '(1 1))))))
