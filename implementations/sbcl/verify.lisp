(load (merge-pathnames "portable.lisp" *load-truename*))
(in-package #:aufheben)

(defun supported (p)
  (let ((kind (field p "kind")))
    (cond ((member kind '("tuple" "branch") :test #'equal) (every #'supported (field p "parts")))
          ((equal kind "counted") (zerop (field p "lo")))
          ((equal kind "list") (supported-list-p p))
          ((equal kind "sequence") (and (not (field p "fail_at")) (supported (field p "element"))))
          (t (member kind '("integer" "affine" "boolean" "weighted" "dependent" "constant" "sample"
                            "float" "binary" "text" "characters" "ipv4" "ipv6" "uuid" "tree" "unique" "set" "filter" "flatmap" "dict" "permutation" "subsequence")
                     :test #'equal)))))

(defun read-file (path)
  (with-open-file (in path :external-format :utf-8)
    (let ((s (make-string (file-length in))))
      (subseq s 0 (read-sequence s in)))))

(defun comparable (x) (parse-json (with-output-to-string (out) (emit-json x out))))

(defun same-json (a b)
  ;; EQUALP alone conflates integer/float and upper/lower-case strings.
  (cond ((hash-table-p a)
         (and (hash-table-p b) (= (hash-table-count a) (hash-table-count b))
              (loop for key being the hash-keys of a using (hash-value value)
                    always (same-json value (field b key :absent)))))
        ((or (stringp a) (stringp b)) (equal a b))
        ((vectorp a) (and (vectorp b) (= (length a) (length b))
                          (every #'same-json a b)))
        (t (eql a b))))

(defun verify (folder)
  (let ((runs 0) (skips 0) (calls 0) (replays 0))
    (dolist (file (directory (merge-pathnames "**/*.json" folder)))
      (let* ((doc (parse-json (read-file file)))
             (budget (field (field doc "settings") "test_cases")))
        (loop for row across (field doc "runs") for index from 0
              for p = (field row "program")
              if (supported p) do
                (let* ((observed (comparable (execute row budget))) (events (field row "trace"))
                       (blob (field (field row "result") "blob")))
                  (dolist (key '("result" "trace"))
                    (unless (same-json (field row key) (field observed key))
                      (error "Different ~a for ~a row ~d" key file index)))
                  (when blob
                    (setf (gethash "op" row) "replay" (gethash "blob" row) blob)
                    (let ((response (comparable (execute row))))
                      (unless (and (equal blob (field response "blob"))
                                   (same-json (field response "event") (aref events (1- (length events)))))
                        (error "Failed replay for ~a row ~d" file index)))
                    (incf replays))
                  (incf calls (length events))
                  (incf runs))
              else do (incf skips))))
    (assert (> runs 0))
    (format t "~d runs, ~d callbacks, ~d replays, ~d skipped~%" runs calls replays skips)))

;; Exercise JSON input independently of the binary tape codec.
(assert (= 9 (double-bits (parse-json "4.4e-323"))))
(assert (= (+ (pow2 63) 31) (double-bits (parse-json "-1.53E-322"))))
(assert (eql -0d0 (parse-json "-0.0")))

(verify (merge-pathnames "../../fixtures/" *load-truename*))
