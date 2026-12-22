#lang racket/base
(require racket/format "ipv4.rkt")
(provide draw-ipv6)

;; Ordered (network, host bits) pairs from Hegel special.rs.
(define networks
  '#(
    (#x00000000000000000000000000000001 0)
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

(define (draw-ipv6 spec integer)
  (define (host bits) (integer 0 (sub1 (expt 2 bits))))
  (if (and (hash-ref spec 'mixed) (zero? (integer 0 1)))
      (draw-ipv4 spec integer)
      (let ([address
             (if (zero? (integer 0 1))
                 (+ (arithmetic-shift (host 64) 64) (host 64))
                 (let ([n (vector-ref networks (integer 0 (sub1 (vector-length networks))))])
                   (+ (car n) (host (cadr n)))))])
        (~r address #:base 16 #:min-width 32 #:pad-string "0"))))
