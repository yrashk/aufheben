(load (merge-pathnames "portable.lisp" *load-truename*))
(in-package #:aufheben)

(loop for line = (read-line *standard-input* nil) while line do
  (write-line
   (handler-case (with-output-to-string (out) (emit-json (execute (parse-json line)) out))
     (error (e) (with-output-to-string (out) (emit-json (list :error (princ-to-string e)) out)))))
  (finish-output))
