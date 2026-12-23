(in-package #:aufheben)

(defun u64 (x) (ldb (byte 64 0) x))
(defun pow2 (k) (ash 1 k))
(defun rotl (x k) (u64 (logior (ash x k) (ash x (- k 64)))))

(defun root (seed)
  (coerce
   (loop for i from 1 to 4
         for a = (u64 (+ seed (* i #x9e3779b97f4a7c15)))
         for b = (u64 (* #xbf58476d1ce4e5b9 (logxor a (ash a -30))))
         for c = (u64 (* #x94d049bb133111eb (logxor b (ash b -27))))
         collect (logxor c (ash c -31)))
   'vector))

(defun word (rng)
  (let* ((a (aref rng 0)) (b (aref rng 1))
         (c (logxor (aref rng 2) a)) (d (logxor (aref rng 3) b)))
    (setf (aref rng 0) (logxor a d)
          (aref rng 1) (logxor b c)
          (aref rng 2) (logxor c (u64 (ash b 17)))
          (aref rng 3) (rotl d 45))
    (u64 (+ a (rotl (u64 (+ a (logxor d b))) 23)))))

(defun unit (rng) (/ (ash (word rng) -11) 9007199254740992d0))

(defun sample-gamma (rng shape)
  (if (< shape 1)
      (* (sample-gamma rng (1+ shape)) (expt (unit rng) (/ shape)))
      (loop with d = (- shape (/ 1d0 3))
            for x = (* (sqrt (* -2d0 (log (- 1d0 (unit rng)))))
                       (cos (* 2d0 pi (unit rng))))
            for a = (+ 1d0 (* x (/ (sqrt (* 9d0 d)))))
            when (plusp a) do
              (let ((v (* a a a)) (u (unit rng)))
                (when (or (< u (- 1d0 (* 0.0331d0 x x x x))) (zerop u)
                          (< (log u) (+ (* 0.5d0 x x) (* d (+ (- 1d0 v) (log v))))))
                  (return (* d v)))))))

(defstruct source rng weights float-weights)

(defun child (parent)
  (let* ((rng (coerce (loop repeat 4 collect (word parent)) 'vector))
         (w (loop for shape in '(0.08d0 0.8d0 0.12d0 2.2d0)
                  collect (sample-gamma rng shape)))
         (fw (loop for i below 17 collect
                   (sample-gamma rng (cond ((= i 16) 4d0) ((<= 9 i 13) 0.125d0) (t 0.25d0))))))
    (flet ((normalize (xs)
             (let ((total (reduce #'+ xs)))
               (mapcar (lambda (x) (/ x total)) xs))))
      (make-source :rng rng :weights (normalize w) :float-weights (normalize fw)))))

(defun uniform-index (rng n &optional (bits 32))
  (flet ((product ()
           (* n (ecase bits
                  (32 (ash (word rng) -32))
                  (64 (word rng))
                  (128 (+ (word rng) (ash (word rng) 64)))))))
    (let ((x (product)))
      (when (> (ldb (byte bits 0) x) (- (pow2 bits) n))
        (incf x (ash (product) (- bits))))
      (ash x (- bits)))))

(defun pick (rng choices) (nth (uniform-index rng (length choices)) choices))
(defun ordered-set (xs) (sort (remove-duplicates xs) #'<))

(defparameter *special*
  (ordered-set
   (append (loop for i from -8 to 8 collect i)
           (loop for i from 4 to 13 for n = (pow2 i)
                 append (list n (1- n) (- n) (- 1 n)))
           (loop for i in '(15 31 63) for n = (pow2 i)
                 append (list (- n) (1- n))))))

(defparameter *diffuse*
  (ordered-set
   (loop for x in (append (loop for i from 16 to 65 collect (pow2 i))
                          (loop for i from 5 to 19 collect (expt 10 i))
                          (loop with n = 1 for i from 1 to 20 do (setf n (* n i))
                                when (>= i 9) collect n)
                          '(510510 6469693230 304250263527210 32589158477190044730))
         append (loop for y from (1- x) to (1+ x) append (list y (- y))))))

(defconstant +edge+ 0.4544300216602538d0)
(defconstant +beta+ 0.09113995667949251d0)
(defconstant +alpha+ 1.5128493557095921d0)
(defconstant +right+ 0.6996197804195076d0)

(defun cdf (x)
  (if (<= (abs x) 256)
      (+ +edge+ (* +beta+ (/ (+ x 256) 512)))
      (let* ((z (/ (sb-kernel:%log2 (1+ (abs x))) 13))
             (outer (+ 0.5d0 (* (if (minusp x) -0.5d0 0.5d0)
                                (/ z (sqrt (+ 2 (* z z))))))))
        (if (minusp x) (* +alpha+ outer)
            (+ +edge+ +beta+ (* +alpha+ (- outer +right+)))))))

;; SunPro range reduction as in the Elixir scalar engine. See LICENSE.expm1.
(defun positive-expm1 (v)
  (let* ((k (round (* v 1.4426950408889634d0)))
         (hi (- v (* k 0.6931471803691238d0)))
         (lo (* k 1.9082149292705877d-10))
         (x (- hi lo)) (c (- hi x lo)) (h (* 0.5d0 x x))
         (poly (reduce (lambda (y a) (+ a (* h y)))
                       '(-2.0109921818362437d-7 4.008217827329362d-6
                         -7.936507578674879d-5 0.0015873015872548146d0
                         -0.03333333333333313d0 1d0)))
         (q (- 3d0 (* poly 0.5d0 x)))
         (e (- (* x (- (* h (/ (- poly q) (- 6d0 (* x q)))) c)) c h))
         (scale (scale-float 1d0 k)))
    (cond ((> k 56) (1- (* (1+ (- x e)) scale)))
          ((< k 20) (* (+ (- x e) (- 1d0 (/ scale))) scale))
          (t (* (1+ (- x (+ e (/ scale)))) scale)))))

(defun nearest (x)
  (multiple-value-bind (n frac) (truncate x)
    (if (>= (abs frac) 0.5d0) (+ n (signum (rational frac))) n)))

(defun sample (rng lower upper)
  (let ((u (+ lower (* (unit rng) (- upper lower)))))
    (if (< +edge+ u (+ +edge+ +beta+))
        (nearest (- (* 512 (/ (- u +edge+) +beta+)) 256))
        (let* ((p (if (<= u +edge+) (/ u +alpha+)
                      (+ +right+ (/ (- u +edge+ +beta+) +alpha+))))
               (y (* 13 (/ (1- (* 2 p)) (sqrt (* 2 p (- 1 p)))))))
          (* (if (minusp y) -1 1)
             (nearest (positive-expm1 (* (abs y) (log 2d0)))))))))

(defun random-bits (rng bound)
  (loop with n = (integer-length bound)
        for v = (ldb (byte n 0)
                     (loop for i below n by 8 sum (ash (ldb (byte 8 32) (word rng)) i)))
        when (<= v bound) return v))

(defun large-integer (rng lo hi)
  (let* ((center (min hi (max lo 0))) (left (- center lo)) (right (- hi center))
         (span (max left right))
         (upper (cdf (+ 0.5d0 (min span most-positive-double-float))))
         (bits (min (integer-length span)
                    (integer-length (sample rng (cdf -0.5d0) upper))))
         (n (if (zerop bits) 0
                (let ((base (pow2 (1- bits))))
                  (+ base (random-bits rng (min (1- base) (- span base))))))))
    (if (and (<= n left) (or (> n right) (logbitp 63 (word rng))))
        (- center n) (+ center n))))

(defun sample-integer (source lo hi)
  (when (or (null source) (= lo hi)) (return-from sample-integer (min hi (max 0 lo))))
  (let* ((rng (source-rng source)) (u (unit rng))
         (wide (> (max (integer-length lo) (integer-length hi)) 127))
         (span (- hi lo))
         (special (loop for x in *special* when (<= lo x hi) collect x)))
    (destructuring-bind (a b c unused) (source-weights source)
      (declare (ignore unused))
      (flet ((landmarks () (loop for x in *diffuse* when (<= lo x hi) collect x)))
        (let ((pool
                (cond ((and (not wide) (< span 256))
                       (let ((xs (ordered-set (append (list lo hi) special (landmarks)))))
                         (when (< u (min 0.5d0 (* 0.01d0 (length xs)))) xs)))
                      ((< u a) (remove-duplicates (list lo hi (1+ lo) (1- hi)) :from-end t))
                      ((and (< u (+ a b)) special) special)
                      ((< u (+ a b c))
                       (if wide
                           (sort (loop for i from 1 to (min 128 (integer-length span))
                                       append (loop for sign in '(-1 1) for x = (* sign (pow2 i))
                                                    when (<= lo x hi) collect x)) #'<)
                           (landmarks))))))
          (cond (pool (pick rng pool))
                (wide (large-integer rng lo hi))
                (t (let ((low (cdf (- lo 0.5d0))) (high (cdf (+ hi 0.5d0))))
                     (if (< (- high low) 1d-13)
                         (+ lo (uniform-index rng (1+ span) 128))
                         (max lo (min hi (sample rng low high))))))))))))
