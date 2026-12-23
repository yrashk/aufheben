(in-package #:aufheben)

;; Ordered network bases and host-bit counts from libhegel 0.53.8
;; special.rs via ../typescript/src/addresses.ts. See LICENSE.hegel.
;; Even a /32 or /128 consumes its own, fixed-zero host choice.
(defparameter *ipv4-networks*
  '#((#x00000000 24)
     (#x0a000000 24)
     (#x64400000 22)
     (#x7f000000 24)
     (#xa9fe0000 16)
     (#xac100000 20)
     (#xc0000000 8)
     (#xc0000000 3)
     (#xc0000008 0)
     (#xc0000009 0)
     (#xc000000a 0)
     (#xc00000aa 0)
     (#xc00000ab 0)
     (#xc0000200 8)
     (#xc01fc400 8)
     (#xc034c100 8)
     (#xc0586300 8)
     (#xc0a80000 16)
     (#xc0af3000 8)
     (#xc6120000 17)
     (#xc6336400 8)
     (#xcb007100 8)
     (#xf0000000 28)
     (#xffffffff 0)))

(defparameter *ipv6-networks*
  '#((#x00000000000000000000000000000001 0)
     (#x00000000000000000000000000000000 0)
     (#x00000000000000000000ffff00000000 32)
     (#x0064ff9b000000000000000000000000 32)
     (#x0064ff9b000100000000000000000000 80)
     (#x01000000000000000000000000000000 64)
     (#x20010000000000000000000000000000 105)
     (#x20010000000000000000000000000000 96)
     (#x20010001000000000000000000000001 0)
     (#x20010001000000000000000000000002 0)
     (#x20010002000000000000000000000000 80)
     (#x20010003000000000000000000000000 96)
     (#x20010004011200000000000000000000 80)
     (#x20010010000000000000000000000000 100)
     (#x20010020000000000000000000000000 100)
     (#x20010db8000000000000000000000000 96)
     (#x20020000000000000000000000000000 112)
     (#x2620004f800000000000000000000000 80)
     (#xfc000000000000000000000000000000 121)
     (#xfe800000000000000000000000000000 118)))

(defun special-address (networks)
  (destructuring-bind (base bits)
      (aref networks (raw-integer-choice 0 (1- (length networks))))
    (+ base (raw-integer-choice 0 (1- (ash 1 bits))))))

(defun word-pair ()
  (let ((mask (1- (ash 1 64))))
    (logior (ash (raw-integer-choice 0 mask) 64) (raw-integer-choice 0 mask))))

(defun ip-addresses (&key version base prefix)
  "Generate IPv4 or IPv6 strings. Supply a 32-bit network BASE and PREFIX together for IPv4."
  (check-type version (member nil 4 6))
  (when (or base prefix)
    (check-type base (unsigned-byte 32))
    (check-type prefix (integer 0 32))
    (assert (and (not (eql version 6)) (zerop (ldb (byte (- 32 prefix) 0) base)))))
  (lambda ()
    (if (or base (eql version 4) (and (null version) (zerop (integer-choice 0 1))))
        (let ((addr (cond (base (raw-integer-choice base (+ base (1- (ash 1 (- 32 prefix))))))
                          ((zerop (raw-integer-choice 0 1))
                           (loop for shift downfrom 24 to 0 by 8
                                 sum (ash (raw-integer-choice 0 255) shift)))
                          (t (special-address *ipv4-networks*)))))
          (format nil "~{~D~^.~}" (loop for shift downfrom 24 to 0 by 8
                                         collect (ldb (byte 8 shift) addr))))
        (let ((addr (if (zerop (raw-integer-choice 0 1))
                        (word-pair)
                        (special-address *ipv6-networks*))))
          (format nil "~(~{~4,'0X~^:~}~)" (loop for shift downfrom 112 to 0 by 16
                                                 collect (ldb (byte 16 shift) addr)))))))

(defun uuids (&key version allow-nil)
  "Generate a hyphenated UUID string. An unconstrained version may allow the nil UUID."
  (check-type version (or null (integer 1 5)))
  (assert (not (and version allow-nil)))
  (lambda ()
    (let ((bits (if (and allow-nil (boolean-choice 0.1d0)) 0
                    (let ((raw (word-pair)))
                      (if version
                          (dpb version (byte 4 76) (dpb 2 (byte 2 62) raw))
                          (max 1 raw))))))
      (format nil "~(~8,'0X-~4,'0X-~4,'0X-~4,'0X-~12,'0X~)"
              (ldb (byte 32 96) bits) (ldb (byte 16 80) bits)
              (ldb (byte 16 64) bits) (ldb (byte 16 48) bits)
              (ldb (byte 48 0) bits)))))
