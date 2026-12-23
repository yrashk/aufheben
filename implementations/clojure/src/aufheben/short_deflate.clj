;; Short V1 blocks following miniz_oxide 0.8.9 (LICENSE.miniz) and RFC 1951.
(ns aufheben.short-deflate
  (:import [java.util.zip Adler32]))

(def ^:private lengths [3 4 5 6 7 8 9 10 11 13 15 17 19 23 27 31 35 43 51 59 67 83 99 115,131])
(def ^:private distances [1 2 3 4 5 7 9 13 17 25 33 49 65 97,129])
(def ^:private order [16 17 18 0 8 7 9 6 10 5 11 4 12 3 13 2 14 1 15])

(defn- widths [symbols minimum]
  (let [counts (frequencies symbols)
        size (max minimum (inc (reduce max 0 symbols)))
        queue (map (fn [[i w]] [w i [i]]) counts)]
    (loop [q (sort queue) serial size sizes (vec (repeat size 0))]
      (if (next q)
        (let [[[a _ xs] [b _ ys]] q
              leaves (into xs ys)]
          (recur (sort (cons [(+ a b) serial leaves] (drop 2 q)))
                 (inc serial) (reduce #(update %1 %2 inc) sizes leaves)))
        (if (= 1 (count counts)) (assoc sizes (ffirst counts) 1) sizes)))))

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

(defn- longest [data i]
  (reduce (fn [[best _ :as acc] j]
            (let [n (loop [k 0]
                      (if (and (< (+ i k) (count data)) (= (data (+ i k)) (data (+ j k))))
                        (recur (inc k)) k))]
              (if (> n best) [n (- i j)] acc)))
          [2 0] (range (dec i) 0 -1)))

(defn- tokens [data]
  (loop [i 0 result []]
    (if (= i (count data))
      (conj result [256 0 0])
      (let [[n d] (longest data i)]
        (if (or (zero? d) (> (first (longest data (inc i))) n))
          (recur (inc i) (conj result [(data i) 0 0]))
          (recur (+ i n) (conj result [(+ 257 (slot lengths n)) n d])))))))

(defn- tables [size items]
  (if (< size 48)
    [(little 3 3) (concat (repeat 144 8) (repeat 112 9) (repeat 24 7) (repeat 8 8)) (repeat 32 5)]
    (let [lit (widths (map first items) 257)
          dist (widths (for [[_ _ d] items :when (pos? d)] (slot distances d)) 1)
          packed (runs (concat lit dist))
          sizes (widths (map first packed) 19)
          table (codes sizes)
          ordered (map sizes order)
          n (max 4 (count (drop-while zero? (reverse ordered))))]
      (when (<= (apply max sizes) 7)
        [(concat (little 5 3) (little (- (count lit) 257) 5) (little (dec (count dist)) 5)
                 (little (- n 4) 4) (mapcat #(little % 3) (take n ordered))
                 (mapcat (fn [[v x w]] (concat (table v) (little x w))) packed))
         lit dist]))))

(defn- item [lit dist [v n d]]
  (if (zero? d) (lit v)
      (let [i (- v 257) j (slot distances d)]
        (concat (lit v) (little (- n (lengths i)) (max 0 (dec (quot i 4))))
                (dist j) (little (- d (distances j)) (max 0 (dec (quot j 2))))))))

(defn pack [^bytes raw]
  (when (<= (alength raw) 147)
    (let [items (tokens (mapv #(bit-and 255 %) raw))]
      (when-let [[header lit dist] (tables (alength raw) items)]
        (let [bits (concat header (mapcat (partial item (codes lit) (codes dist)) items))
              body (map #(reduce + (map-indexed (fn [i b] (bit-shift-left b i)) %))
                        (partition-all 8 bits))
              checksum (.getValue (doto (Adler32.) (.update raw)))
              trailer (for [i [24 16 8 0]] (bit-shift-right checksum i))]
          (byte-array (map unchecked-byte (concat [120 156] body trailer))))))))
