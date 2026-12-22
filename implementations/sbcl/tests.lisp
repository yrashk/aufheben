(load (merge-pathnames "hegel.lisp" *load-truename*))
(in-package #:aufheben)

(defun rejects (fn)
  (handler-case (progn (funcall fn) nil) (error () t)))

(defun dependent-property ()
  (let* ((g (integers 0 1)) (a (draw g)) (b (draw g)))
    (draw (integers (min a b) (max a b)))))

(let (rows)
  (assert (eq :pass (check #'dependent-property :seed 15755400384264957320 :test-cases 11
                           :observe (lambda (e) (push (getf e :draws) rows)))))
  (assert (= 11 (length rows)))
  (assert (equalp #(1 1 1) (first rows)))
  (assert (rejects (lambda ()
                     (replay (lambda () (dependent-property) (fail))
                             (encode-tape '(0 0 1)))))))

(let (draws)
  (check (lambda () (draw (integers -4611686018427387904 -2251799813685248)))
         :seed 16633419129765897195 :test-cases 8
         :observe (lambda (e) (push (aref (getf e :draws) 0) draws)))
  (assert (= -274137075841485792 (nth 3 (reverse draws)))))

(let ((g (integers -30 30)))
  (flet ((property () (let ((n (draw g))) (assume (evenp n)) (when (>= n 7) (fail)))))
    (let* ((r (check #'property :seed 7 :test-cases 128)) (blob (failure-blob r)))
      (assert (equal '(8) (failure-values r)))
      (assert (equal '(8) (failure-values (replay #'property blob))))
      (assert (rejects (lambda () (replay (lambda () (when (> (draw g) 8) (fail))) blob))))
      (assert (rejects (lambda () (replay #'property "!!!!")))))))

;; Self-hosted intervals, nested runs, stream isolation and lossless bignum tapes.
(let ((count 0))
  (assert
   (eq :pass
       (check (lambda ()
                (incf count)
                (let* ((a (draw (integers (- (pow2 257)) (pow2 257))))
                       (b (draw (integers (- (pow2 257)) (pow2 257))))
                       (sample (integers (min a b) (max a b)))
                       (seed (draw (integers 0 (1- (pow2 64))))))
                  (flet ((subrun ()
                           (let (xs)
                             (check (lambda ()
                                      (let ((v (draw sample)))
                                        (assert (<= (min a b) v (max a b)))
                                        (push v xs)))
                                    :seed seed :test-cases 12)
                             xs)))
                    (assert (equal (subrun) (subrun))))
                  (let ((tape (list a b seed (draw (booleans 0.25d0)))))
                    (assert (equal tape (decode-tape (encode-tape tape)))))
                  (assert (draw (booleans 1)))
                  (assert (null (draw (booleans 0))))))
              :seed 981721 :test-cases 100)))
  (assert (= count 100)))

(flet ((reject-all () (draw (integers 0 1)) (assume nil)))
  (assert (eq :health-check (check #'reject-all)))
  (assert (eq :unsatisfiable (check #'reject-all :suppress-filter t))))
(format t "Native SBCL checks passed.~%")
