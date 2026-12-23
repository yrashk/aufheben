(in-package #:aufheben)

(defparameter *alphabet* "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/")

(defun base64 (bytes)
  (with-output-to-string (out)
    (loop for i below (length bytes) by 3
          for n = (min 3 (- (length bytes) i))
          for x = (loop for j below n sum (ash (aref bytes (+ i j)) (- 16 (* j 8))))
          do (dotimes (j 4)
               (write-char (if (> j n) #\=
                               (char *alphabet* (ldb (byte 6 (- 18 (* 6 j))) x))) out)))))

(defun unbase64 (s)
  (unless (and (stringp s) (<= 4 (length s) 16777216) (zerop (mod (length s) 4)))
    (error "Invalid base64 length"))
  (let ((bytes (make-array 16 :element-type '(unsigned-byte 8) :adjustable t :fill-pointer 0)))
    (loop for i below (length s) by 4
          for n = (or (position #\= s :start i :end (+ i 4)) (+ i 4))
          for x = (loop for j from i below n
                        sum (ash (or (position (char s j) *alphabet*) (error "Invalid base64"))
                                 (- 18 (* 6 (- j i)))))
          do (dotimes (j (- n i 1)) (vector-push-extend (ldb (byte 8 (- 16 (* 8 j))) x) bytes)))
    (unless (string= s (base64 bytes)) (error "Noncanonical base64"))
    bytes))

;; The system compression library is used only for RFC 1950 framing and DEFLATE.
(sb-alien:load-shared-object "libz.so.1")
(macrolet ((declare-codec (c-name lisp-name)
             `(sb-alien:define-alien-routine (,c-name ,lisp-name) sb-alien:int
                (dest sb-alien:system-area-pointer) (size (* sb-alien:unsigned-long))
                (src sb-alien:system-area-pointer) (n sb-alien:unsigned-long))))
  (declare-codec "compress" z-compress)
  (declare-codec "uncompress" z-uncompress))

(defun codec (bytes compress)
  (let* ((n (length bytes)) (src (make-array n :element-type '(unsigned-byte 8) :initial-contents bytes)))
    (loop for cap = (if compress (+ n 128) (max n 128)) then (* 2 cap)
          while (<= cap 16777216)
          for dest = (make-array cap :element-type '(unsigned-byte 8))
          do (sb-alien:with-alien ((size sb-alien:unsigned-long cap))
               (sb-sys:with-pinned-objects (src dest)
                 (case (funcall (if compress #'z-compress #'z-uncompress)
                                (sb-sys:vector-sap dest) (sb-alien:addr size) (sb-sys:vector-sap src) n)
                   (0 (return (subseq dest 0 size)))
                   (-5 nil)
                   (otherwise (error "Invalid compressed tape")))))
          finally (error "Oversize tape"))))

(load (merge-pathnames "deflate.lisp" *load-truename*))

(defun double-bits (x) (u64 (sb-kernel:double-float-bits x)))
(defun bits-double (n)
  (sb-kernel:make-double-float (ash (if (logbitp 63 n) (- n (pow2 64)) n) -32)
                               (ldb (byte 32 0) n)))

;; Preserve unused non-scalar text separately from strings and octets.
(defstruct raw-text data)

(defun encode-tape (values)
  (let ((data (make-array 32 :element-type '(unsigned-byte 8) :adjustable t :fill-pointer 0)))
    (labels ((emit (x &optional (n 1))
               (dotimes (i n) (vector-push-extend (ldb (byte 8 (* i 8)) x) data)))
             (records (xs)
               (emit (length xs) 4)
               (dolist (x xs)
                 (etypecase x
                   (cons (assert (eq :clone (car x))) (emit 5) (records (cdr x)))
                   (integer
                    (let ((size (1+ (floor (integer-length x) 8))))
                      (emit 0) (emit 10) (emit size 4) (emit x size)))
                   (double-float (emit 2) (emit (double-bits x) 8))
                   (boolean (emit 1) (emit (if x 1 0)))
                   ((vector (unsigned-byte 8))
                    (emit 3) (emit (length x) 4)
                    (loop for b across x do (emit b)))
                   (raw-text
                    (let ((words (raw-text-data x)))
                      (emit 4) (emit (/ (length words) 4) 4)
                      (loop for b across words do (emit b))))
                   (string
                    (emit 4) (emit (length x) 4)
                    (loop for c across x for n = (char-code c) do
                      (when (<= #xd800 n #xdfff) (error "Invalid scalar"))
                      (emit n 4)))))))
      (records values)
      (let ((packed (short-deflate data)))
        (base64 (if (< (length packed) (length data))
                    (concatenate 'vector #(1) packed) (concatenate 'vector #(0) data)))))))

(defun decode-tape (blob)
  (let* ((bytes (unbase64 blob))
         (data (ecase (aref bytes 0) (0 (subseq bytes 1)) (1 (codec (subseq bytes 1) nil))))
         (i 0))
    (labels ((take (&optional (n 1))
               (unless (<= 0 n (- (length data) i)) (error "Truncated tape"))
               (loop for j below n sum (ash (prog1 (aref data i) (incf i)) (* 8 j))))
             (item (depth)
               (ecase (take)
                 ;; Validate every declared nested choice, even after a
                 ;; consumed prefix. Keep its position distinct from scalars.
                 (5 (when (>= depth 100) (error "Clone nesting too deep"))
                    (cons :clone (loop repeat (take 4) collect (item (1+ depth)))))
                 (3 (let ((n (take 4)))
                      (when (> n (- (length data) i)) (error "Truncated octets"))
                      (subseq data i (incf i n))))
                 (4 (let ((n (take 4)))
                      (when (> (* 4 n) (- (length data) i)) (error "Truncated string"))
                      (let ((out (make-string n)) (start i))
                        (dotimes (j n out)
                          (let ((x (take 4)))
                            (when (or (> x #x10ffff) (<= #xd800 x #xdfff))
                              (setf i (+ start (* n 4)))
                              (return (make-raw-text :data (subseq data start i))))
                            (setf (char out j) (code-char x)))))))
                 (2 (bits-double (take 8)))
                 (1 (not (zerop (take))))
                 (0 (let* ((tag (take)) (n (cond ((< tag 10) (pow2 (mod tag 5)))
                                                 ((= tag 10) (take 4)) (t (error "Invalid tag"))))
                           (v (take n)))
                      (if (and (not (<= 5 tag 9)) (plusp n) (logbitp (1- (* 8 n)) v))
                          (- v (pow2 (* 8 n))) v))))))
      (loop repeat (take 4) collect (item 0)))))
