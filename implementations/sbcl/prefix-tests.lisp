(load (merge-pathnames "portable.lisp" *load-truename*))
(in-package #:aufheben)

;; Replay is independent of whether a fresh search can shrink this shape.
(let* ((request (parse-json "{\"op\":\"replay\",\"blob\":\"AAMAAAAACgEAAAACAAoBAAAAAwAKAQAAAAc=\",\"program\":{\"kind\":\"list\",\"lo\":0,\"hi\":7,\"minimum\":3,\"maximum\":3,\"fail_at\":12}}"))
       (program (field request "program")))
  (assert (not (supported-list-p program)))
  (loop for n from 3 downto 0
        for total in '(12 5 2 0)
        do (setf (gethash "minimum" program) n
                 (gethash "maximum" program) n
                 (gethash "fail_at" program) total)
           (let* ((response (execute request))
                  (event (getf response :event)))
             (assert (equal "fail" (getf event :verdict)))
             (assert (equal (subseq '(2 3 7) 0 n) (decode-tape (getf response :blob))))
             (incf (gethash "fail_at" program))
             (assert (equal "pass" (getf (getf (execute request) :event) :verdict)))))
  (setf (gethash "op" request) "run")
  (assert (handler-case (progn (execute request) nil)
            (simple-error (e) (equal "Unsupported list shrinking" (princ-to-string e))))))

;; A signed list may replay even when its lower bound rules out shrinking.
(let* ((q (parse-json "{\"op\":\"replay\",\"blob\":\"AAUAAAABAAAKAQAAAP0BAAAKAQAAAAUBAA==\",\"program\":{\"kind\":\"list\",\"lo\":-5,\"hi\":5,\"minimum\":1,\"maximum\":3,\"fail_at\":0}}"))
       (p (field q "program")))
  (assert (not (supported-list-p p)))
  (assert (equal "pass" (getf (getf (execute q) :event) :verdict)))
  (setf (gethash "minimum" p) 2)
  (let ((response (execute q)))
    (assert (equal "fail" (getf (getf response :event) :verdict)))
    (assert (equal "AAUAAAABAQAKAQAAAP0BAQAKAQAAAAUBAA==" (getf response :blob)))))
