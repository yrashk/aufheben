;; Short V1 blocks following miniz_oxide 0.8.9 (LICENSE.miniz) and RFC 1951.
(ns aufheben.short-deflate
  (:import [java.util.zip Adler32]))

(def ^:private lengths [3 4 5 6 7 8 9 10 11 13 15 17 19 23 27 31 35 43 51 59 67 83 99 115 131 163 195 227 258])
(def ^:private distances [1 2 3 4 5 7 9 13 17 25 33 49 65 97 129 193 257 385 513 769 1025 1537 2049 3073 4097 6145])
(def ^:private order [16 17 18 0 8 7 9 6 10 5 11 4 12 3 13 2 14 1 15])

(defn- limit-widths [sizes counts limit]
  ;; Each split preserves space and adds a leaf. Retire one excess
  ;; deepest slot per split to preserve the number of symbols.
  (let [depths (frequencies (for [w sizes :when (pos? w)] (min w limit)))
        slots (reduce + (for [[w n] depths] (bit-shift-left n (- limit w))))
        ranked (reverse (sort-by (juxt val key) counts))]
    (loop [depths depths excess (- slots (bit-shift-left 1 limit))]
      (if (pos? excess)
        (let [w (first (filter #(pos? (get depths % 0)) (range (dec limit) 0 -1)))]
          (recur (-> depths (update limit dec) (update w dec)
                     (update (inc w) (fnil + 0) 2))
                 (dec excess)))
        (let [widths (mapcat #(repeat (get depths % 0) %) (range 1 (inc limit)))]
          (reduce (fn [v [i w]] (assoc v i w)) sizes (map vector (map key ranked) widths)))))))

(defn- widths [symbols minimum limit]
  (let [counts (frequencies symbols)
        size (max minimum (inc (reduce max 0 symbols)))
        queue (map (fn [[i w]] [w i [i]]) counts)]
    (loop [q (sort queue) serial size sizes (vec (repeat size 0))]
      (if (next q)
        (let [[[a _ xs] [b _ ys]] q
              leaves (into xs ys)]
          (recur (sort (cons [(+ a b) serial leaves] (drop 2 q)))
                 (inc serial) (reduce #(update %1 %2 inc) sizes leaves)))
        (cond (= 1 (count counts)) (assoc sizes (ffirst counts) 1)
              (> (apply max sizes) limit) (limit-widths sizes counts limit)
              :else sizes)))))

(defn- little [n w]
  (map #(bit-and 1 (bit-shift-right n %)) (range w)))

(defn- codes [sizes]
  (let [ordered (sort (keep-indexed (fn [i w] (when (pos? w) [w i])) sizes))]
    (first (reduce (fn [[table prev n] [w i]]
                     (let [code (bit-shift-left n (- w prev))]
                       [(assoc table i (reverse (little code w))) w (inc code)]))
                   [{} 0 0] ordered))))

(defn- repeats [w n]
  (cond (< n 3) (repeat n [w 0 0])
        (pos? w) (cons [16 (- (min 6 n) 3) 2] (repeats w (- n 6)))
        (<= n 10) [[17 (- n 3) 3]]
        :else (cons [18 (- (min 138 n) 11) 7] (repeats 0 (- n 138)))))

(defn- runs [sizes]
  (mapcat (fn [[w & more :as xs]]
            (if (zero? w) (repeats 0 (count xs))
                (cons [w 0 0] (repeats w (count more)))))
          (partition-by identity sizes)))

(defn- slot [table x] (dec (count (take-while #(<= % x) table))))

(defn- chain [data]
  (loop [i 1 heads {} prior [0]]
    (if (>= (+ i 2) (count data))
      prior
      (let [key (bit-and 32767 (bit-xor (bit-shift-left (data i) 10)
                                       (bit-shift-left (data (inc i)) 5)
                                       (data (+ i 2))))]
        (recur (inc i) (assoc heads key i) (conj prior (heads key 0)))))))

(defn- longest [data prior i start]
  ;; Three suffix misses or one hit exhaust a miniz probe group.
  (let [limit (min 258 (- (count data) i))]
    (loop [j i best start distance 0 groups (if (< start 32) 43 11) left 3]
      (if (or (>= best limit) (zero? groups) (zero? (prior j)))
        [best distance]
        (let [p (prior j)]
          (cond
            (and (= (data (+ i best -1)) (data (+ p best -1)))
                 (= (data (+ i best)) (data (+ p best))))
            (let [k (loop [k 0]
                      (if (and (< k limit) (= (data (+ i k)) (data (+ p k))))
                        (recur (inc k)) k))]
              (recur p (max k best) (if (> k best) (- i p) distance) (dec groups) 3))
            (= left 1) (recur p best distance (dec groups) 3)
            :else (recur p best distance groups (dec left))))))))

(defn- tokens [data]
  (let [prior (chain data)]
    (loop [i 0 result [] pending nil]
      (if (= i (count data))
        (conj result [256 0 0])
        (let [[n d] (or pending (longest data prior i 2))
              next-match (when (and (pos? d) (< n 128)) (longest data prior (inc i) n))]
          (if (or (zero? d) (and next-match (pos? (second next-match))))
            (recur (inc i) (conj result [(data i) 0 0]) next-match)
            (recur (+ i n) (conj result [(+ 257 (slot lengths n)) n d]) nil)))))))

(defn- tables [size items]
  (if (< size 48)
    [(little 3 3) (concat (repeat 144 8) (repeat 112 9) (repeat 24 7) (repeat 8 8)) (repeat 32 5)]
    (let [lit (widths (map first items) 257 15)
          dist (widths (for [[_ _ d] items :when (pos? d)] (slot distances d)) 1 15)
          packed (runs (concat lit dist))
          sizes (widths (map first packed) 19 7)
          table (codes sizes)
          ordered (map sizes order)
          n (max 4 (count (drop-while zero? (reverse ordered))))]
      [(concat (little 5 3) (little (- (count lit) 257) 5) (little (dec (count dist)) 5)
               (little (- n 4) 4) (mapcat #(little % 3) (take n ordered))
               (mapcat (fn [[v x w]] (concat (table v) (little x w))) packed))
       lit dist])))

(defn- item [lit dist [v n d]]
  (if (zero? d) (lit v)
      (let [i (- v 257) j (slot distances d)]
        (concat (lit v) (little (- n (lengths i)) (if (= i 28) 0 (max 0 (dec (quot i 4)))))
                (dist j) (little (- d (distances j)) (max 0 (dec (quot j 2))))))))

(defn pack [^bytes raw]
  (when (<= (alength raw) 8192)
    (let [items (tokens (mapv #(bit-and 255 %) raw))]
      (when-let [[header lit dist] (tables (alength raw) items)]
        (let [bits (concat header (mapcat (partial item (codes lit) (codes dist)) items))
              body (map #(reduce + (map-indexed (fn [i b] (bit-shift-left b i)) %))
                        (partition-all 8 bits))
              checksum (.getValue (doto (Adler32.) (.update raw)))
              trailer (for [i [24 16 8 0]] (bit-shift-right checksum i))]
          (byte-array (map unchecked-byte (concat [120 156] body trailer))))))))
