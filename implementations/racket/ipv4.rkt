#lang racket/base
(require racket/string)
(provide draw-ipv4)

;; Ordered (network, maximum offset) pairs from Hegel special.rs.
(define networks
  '#(
    (#x00000000 16777215) (#x0a000000 16777215) (#x64400000 4194303)
    (#x7f000000 16777215) (#xa9fe0000 65535) (#xac100000 1048575)
    (#xc0000000 255) (#xc0000000 7) (#xc0000008 0)
    (#xc0000009 0) (#xc000000a 0) (#xc00000aa 0)
    (#xc00000ab 0) (#xc0000200 255) (#xc01fc400 255)
    (#xc034c100 255) (#xc0586300 255) (#xc0a80000 65535)
    (#xc0af3000 255) (#xc6120000 131071) (#xc6336400 255)
    (#xcb007100 255) (#xf0000000 268435455) (#xffffffff 0)))

(define (draw-ipv4 spec integer)
  (define address
    (cond [(hash-has-key? spec 'base)
           (define base (hash-ref spec 'base))
           (integer base (+ base (sub1 (expt 2 (- 32 (hash-ref spec 'prefix))))))]
          [(zero? (integer 0 1))
           (for/fold ([n 0]) ([i 4]) (+ (* n 256) (integer 0 255)))]
          [else
           (define network (vector-ref networks (integer 0 (sub1 (vector-length networks)))))
           (+ (car network) (integer 0 (cadr network)))]))
  (string-join (for/list ([shift '(24 16 8 0)])
                 (number->string (bitwise-bit-field address shift (+ shift 8)))) "."))
