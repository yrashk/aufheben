(ns aufheben.counted
  (:require [aufheben.stream :as stream]
            [hegel-clj.generator :as g]))

(defn- bound [{:keys [maximum sized?]} n]
  (if sized? (quot maximum (max 1 n)) maximum))

(defn draw! [tc draw maximum sized?]
  (when-not (and (integer? maximum) (<= 0 maximum Integer/MAX_VALUE))
    (throw (IllegalArgumentException. "invalid counted maximum")))
  (let [spec {:maximum maximum :sized? sized?}
        n (draw (g/wide-integer 0 maximum))
        element (g/wide-integer 0 (bound spec n))]
    (when (= 1 (count @(:nodes tc)))
      (vreset! (:counted tc) spec))
    (vec (repeatedly n #(draw element)))))

(defn- zeros [k] (into [k] (repeat k 0)))

(defn- empty-neighbors! [n maximum probe]
  ;; A main-loop improvement restarts the sweep. The six local sweeps
  ;; preserve repeated overruns, even if the same count already appeared.
  (dotimes [_ (if (> n 10) 2 1)]
    (when (pos? maximum)
      (doseq [k (distinct [1 maximum])] (probe [k] 16 false)))
    (dotimes [_ 6]
      (doseq [k (range 2 (min maximum 6)) :when (not= k n)]
        (probe [k] 0 false)))))

(defn- coarse! [initial probe]
  (doseq [[i v] (map-indexed vector initial) :when (<= 1 v 10)]
    (probe (assoc initial i 0) 0 false))
  (loop [xs initial vs (seq (distinct initial))]
    (when-let [x (first vs)]
      (if (and (pos? x) (> (get (frequencies xs) x 0) 1))
        (when (not= x (first initial))
          (let [next-xs (replace {x 0} xs)]
            (probe next-xs 0 true)
            (recur next-xs (next vs))))
        (recur xs (next vs))))))

(defn- pair! [[_ a b] limit prior probe]
  (let [seen (volatile! (set (for [[n v] prior :when (= 1 n)] v)))
        shorter (fn [v]
                  (when (and (<= v limit) (not (@seen v)))
                    (vswap! seen conj v)
                    (probe [1 v] 0 false)))]
    (when (pos? a) (probe [2 0 b] 0 false))
    (when (pos? b) (probe [2 a 0] 0 false))
    (when (= 2 a) (shorter 1))
    (when (and (pos? a) (pos? b)) (probe [2 0 0] 0 true))
    (doseq [x [0 1 2 4 3 7 8 limit]] (shorter x))))

(defn- many! [start limit known attempt]
  (let [k (first start)
        nearer (take-while #(< % k) (iterate #(max (inc %) (quot (+ k %) 2)) (quot k 2)))
        local (volatile! start)]
    (doseq [i (range 1 (inc k))] (attempt (assoc start i 0) 0 false))
    ;; Coalesce repeated choices, including repetitions of the count.
    (loop []
      (let [before @local]
        (doseq [x (distinct before) :when (and (pos? x) (> (get (frequencies @local) x 0) 1))]
          (when (= x k)
            (doseq [n [(quot k 2) (- k 2) (dec k)]]
              (attempt (replace {k n} (subvec @local 0 (inc n))) 0 false)))
          (when (> (get (frequencies (rest @local)) x 0) 1)
            (vswap! local #(assoc (replace {x 0} %) 0 k))
            (attempt @local 0 true)))
        (when (not= before @local) (recur))))
    (doseq [i (range 1 (inc k))]
      (vswap! local assoc i 0)
      (attempt @local 0 true))
    ;; A known prefix predicts a short tape without invoking the callback.
    (doseq [i (range (max 1 (- k 8)) k)
            :let [prefix (subvec (zeros (dec k)) 0 (inc i))]
            :when (not-any? #(= prefix (take (count prefix) %)) @known)]
      (attempt prefix 0 false))
    (doseq [n (concat [1 (- k (Integer/highestOneBit (int k)))]
                      (map #(quot k %) [2 3 5 7 10]) [(- k 2) (dec k)] nearer)
            :when (pos? n)]
      (attempt (zeros n) 0 false))
    (doseq [i (range 1 (min 8 k)) n nearer :when (and (<= i n) (<= (- k n) limit))]
      (attempt (assoc (zeros n) i (- k n)) 0 false))
    (doseq [i (range 1 (min k 4)) v [2 4 3 7 8 limit] :when (<= v limit)]
      (attempt (assoc (zeros (dec k)) i v) 0 false))))

(defn- positive! [{:keys [maximum] :as spec} initial start prior probe]
  (let [[k a b] start
        limit (bound spec k)
        ;; A passing zero probe leaves the unit reading in the retained prefix.
        zero-fails? (and (= k 1) (pos? a) (second (probe [1 0] 0 false)))
        base (if (and (= k 1) (pos? a) (not zero-fails?)) 1 0)
        prefix (into [k] (repeat k base))
        changed (not= prefix start)
        known (volatile! (case (int k)
                           1 #{start}
                           2 (set [[2 a 0] [2 0 b]])
                           (conj (set prior) initial)))
        attempt (fn [xs extra adopt]
                  (when-not (@known xs)
                    (vswap! known conj xs)
                    (probe xs extra adopt)))
        elements (fn [values extra]
                   (doseq [i (range 1 (inc k)) x values]
                     (attempt (assoc (zeros k) i x) extra false)))]
    (case (int k)
      1 (when (and (= base 1) (> a 1))
          ;; Deleting the count leaves a lone word, unless that prefix
          ;; already has a known continuation in the original packet.
          (when (not= a (first initial))
            (dotimes [_ 2] (probe [a] 0 false)))
          (attempt [1 1] 0 true))
      2 (pair! start limit prior probe)
      (many! start limit known attempt))
    (dotimes [_ (if changed 2 1)]
      (doseq [n (distinct [(inc k) maximum]) :when (< k n (inc maximum))]
        (probe (assoc prefix 0 n) 16 false))
      (elements [(min (inc base) limit) limit] 16)
      (dotimes [_ 6]
        (doseq [delta (range 1 6) :let [n (+ k delta)]]
          (when (<= n maximum)
            (when (and (not= n (inc k)) (not= n maximum)
                       (or changed (not= n (first initial))))
              (probe (assoc prefix 0 n) 0 false))
            (when (not= limit (bound spec n))
              (dotimes [_ 5] (probe [n] k false))))
          (when (and (>= k 3) (< delta k))
            (attempt (zeros (- k delta)) 0 false)))
        (elements (range (inc base) (inc (min (+ base 5) limit))) 0)))))

(defn minimize [root {:keys [maximum] :as spec} initial evaluate]
  (let [n (first initial)
        best (volatile! initial)
        ;; Continuations consume a fresh stream even for a complete tape.
        ;; The callback sees only the permitted prefix on a short attempt.
        probe (fn [prefix extra adopt]
                (let [k (first prefix)
                      xs (if (zero? extra) prefix
                           (let [rng (stream/spawn root)
                                 missing (- (inc k) (count prefix))]
                             (into prefix (repeatedly (min missing extra)
                                            #(stream/draw rng 0 (bound spec k))))))
                      failed (evaluate xs adopt)]
                  (when (and failed (neg? (compare xs @best))) (vreset! best xs))
                  [xs failed]))]
    (when (> n 10) (coarse! initial probe))
    (if (or (zero? n) (second (probe [0] 0 (> n 10))))
      (empty-neighbors! n maximum probe)
      (when (<= maximum 10)
        ;; Discover the minimum by re-entering the property. Keep completed
        ;; passing and rejected tapes for subsequent duplicate detection.
        (loop [k 1 prior []]
          (let [start (assoc (subvec initial 0 (inc k)) 0 k)]
            (if (or (= k n) (second (probe start 0 true)))
              (positive! spec initial start (conj prior start) probe)
              (recur (inc k) (into (conj prior start)
                                   (repeatedly 3 #(first (probe [k] 16 false))))))))))
    @best))
