;;;; Native properties for SBCL.
(defpackage #:aufheben
  (:use #:cl)
  (:export #:check #:replay #:clone-stream #:draw #:draw-counted #:integers #:floats #:booleans #:vectors #:binary-trees #:tuples #:one-of #:assume #:fail
           #:ip-addresses #:uuids #:byte-strings #:text #:characters
           #:filtered #:selections #:bind-generator #:map-generator #:failure #:failure-blob #:failure-values))
(in-package #:aufheben)

(load (merge-pathnames "random.lisp" *load-truename*))
(load (merge-pathnames "tape.lisp" *load-truename*))
(load (merge-pathnames "shrink.lisp" *load-truename*))
(load (merge-pathnames "child-shrink.lisp" *load-truename*))
(load (merge-pathnames "list-shrink.lisp" *load-truename*))
(load (merge-pathnames "engine.lisp" *load-truename*))
(load (merge-pathnames "floats.lisp" *load-truename*))
(load (merge-pathnames "tree.lisp" *load-truename*))
(load (merge-pathnames "addresses.lisp" *load-truename*))
(load (merge-pathnames "sized.lisp" *load-truename*))
