(ns aufheben.shrink
  (:require [aufheben.stream :refer [pow2 width]]))

(defn- bisect [a b attempt]
  (loop [lo a hi b]
    (when (> (- hi lo) 1)
      (let [m (+ lo (quot (- hi lo) 2))]
        (if (attempt m) (recur m hi) (recur lo m))))))

(defn- search [attempt]
  (loop [k 1N]
    (if (attempt k)
      (recur (if (< k 5) (inc k) (* 2 k)))
      (when (> k 5) (bisect (quot k 2) k attempt)))))

(defn- stabilize [current step]
  (loop []
    (let [before (current)]
      (step)
      (when (not= before (current)) (recur)))))

(defn- strip-factor [n d]
  (loop [x n]
    (if (and (pos? x) (zero? (rem x d))) (recur (quot x d)) x)))

(defn- minimize [current magnitude prefix]
  (let [size #(abs (current))]
    (magnitude 0N)
    (magnitude 1N)
    (let [x (size) bits (width x)]
      (search #(and (< % bits) (magnitude (mod x (pow2 (- bits %)))))))
    (let [x (size) bits (width x)]
      (when (> bits 8)
        (magnitude (quot x (pow2 (- bits 8))))
        (magnitude (mod x 256))))
    (stabilize size
      (fn []
        (when (pos? (size))
          (let [x (size)]
            (search #(and (< % 128) (magnitude (quot x (pow2 %))))))
          (doseq [d [3 5 7 10] :when (>= (size) d)]
            (magnitude (quot (size) d)))
          (loop [n (size) d 2]
            (if (or (> d 1000) (> (* d d) n))
              (when (> n 7) (magnitude (quot (size) n)))
              (let [q (strip-factor n d)]
                (when (and (> d 7) (< q n)) (magnitude (quot (size) d)))
                (recur q (inc d)))))
          (doseq [d [10 2] :let [n (size)] :when (pos? n)]
            (let [power (quot n (strip-factor n d))]
              (when (< 1 power n) (magnitude power))))
          (doseq [step [2 1] :let [x (size)]]
            (search #(let [v (- x (* step %))] (and (>= v 0) (magnitude v))))))))
    (let [x (current) bits (width (abs x))]
      (when (> bits 8)
        (loop [keep 2 step 1]
          (when (and (< keep bits) (not (prefix (quot x (pow2 (- bits keep))))))
            (let [step (if (and (>= keep 8) (zero? (bit-and keep (dec keep))))
                         (quot keep 2) step)]
              (recur (+ keep step) step))))))))

(defn- rank [x] (- (* 2 (abs x)) (if (pos? x) 1 0)))

(defn integer [lo hi initial evaluate]
  ;; Work in distances from the simplest allowed value. Negative-only
  ;; intervals use reflected distances. Cache failed as well as passing probes.
  (let [lo (bigint lo) hi (bigint hi) origin (max lo (min hi 0N))
        reflect (if (neg? hi) - identity)
        decode #(+ origin (reflect %))
        low (if (neg? hi) 0N (- lo origin))
        high (if (neg? hi) (- hi lo) (- hi origin))
        best (volatile! (reflect (- (bigint initial) origin)))
        seen (volatile! {@best true})
        paired (min (- low) high)]
    (letfn [(attempt [probe x]
              (or (= x @best)
                  (and (<= low x high)
                       (let [better (< (rank x) (rank @best))]
                         (and (or better probe)
                              (if (contains? @seen x) (get @seen x)
                                (let [fails (evaluate (decode x) better)]
                                  (vswap! seen assoc x fails)
                                  fails))
                              better (do (vreset! best x) true))))))
            (smaller [x] (attempt false x))
            (magnitude [x] (or (smaller x) (and (pos? x) (smaller (- x)))))
            (neighbor [anchor delta]
              (let [d (abs anchor)
                    j (+ delta (if (<= d paired) (rank anchor) (+ d paired)))]
                (when (<= 0 j (- high low))
                  (attempt true
                    (cond (> j (* 2 paired)) (if (> high (- low)) (- j paired) (- paired j))
                          (odd? j) (inc (quot j 2))
                          :else (- (quot j 2)))))))
            (binary [] (when-not (neg? hi) (bisect 0N @best (complement smaller))))
            (mutate []
              (let [x @best]
                (doseq [i (range 1 6)] (neighbor x i) (neighbor x (- i)))))
            (run [step]
              (let [old @best]
                (if (= step mutate) (step) (stabilize #(deref best) step))
                (not= old @best)))]
      ;; Successful passes move to the front of the next sweep.
      (loop [passes [#(smaller 0N) #(when (neg? @best) (smaller (- @best)))
                     #(minimize (fn [] @best) magnitude smaller)
                     binary binary
                     #(do (neighbor @best 1) (attempt true (if (> high (- low)) high low)))
                     mutate]]
        (let [groups (group-by run passes)]
          (when (seq (groups true)) (recur (concat (groups true) (groups false))))))
      (decode @best))))
