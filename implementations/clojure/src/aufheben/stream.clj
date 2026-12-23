(ns aufheben.stream)

;; Each case gets a private xoshiro256++ stream seeded from the root.
(defn- mix [^long x]
  (let [a (unchecked-multiply (bit-xor x (unsigned-bit-shift-right x 30))
                              (unchecked-long 0xbf58476d1ce4e5b9))
        b (unchecked-multiply (bit-xor a (unsigned-bit-shift-right a 27))
                              (unchecked-long 0x94d049bb133111eb))]
    (bit-xor b (unsigned-bit-shift-right b 31))))

(defn root [seed]
  (->> (unchecked-long seed)
       (iterate #(unchecked-add % (unchecked-long 0x9e3779b97f4a7c15)))
       rest (take 4) (map mix) long-array))

(defn- word ^long [^longs s]
  (let [a (aget s 0) b (aget s 1)
        c (bit-xor a (aget s 2)) d (bit-xor b (aget s 3))
        out (unchecked-add a (Long/rotateLeft (unchecked-add a (aget s 3)) 23))]
    (aset s 0 (bit-xor a d))
    (aset s 1 (bit-xor b c))
    (aset s 2 (bit-xor c (bit-shift-left b 17)))
    (aset s 3 (Long/rotateLeft d 45))
    out))

(defn- unit ^double [s]
  (/ (double (unsigned-bit-shift-right (word s) 11)) 9007199254740992.0))

(defn- gamma ^double [s ^double shape]
  (if (< shape 1)
    (* (gamma s (inc shape)) (Math/pow (unit s) (/ 1.0 shape)))
    (let [d (- shape (/ 1.0 3)) k (/ 1.0 (Math/sqrt (* 9 d)))]
      (loop []
        (let [x (* (Math/sqrt (* -2 (Math/log (- 1 (unit s)))))
                   (Math/cos (* 2 Math/PI (unit s))))
              t (+ 1 (* k x))]
          (if (pos? t)
            (let [v (* t t t) u (unit s)]
              (if (or (< u (- 1 (* 0.0331 x x x x)))
                      (< (Math/log u) (+ (* 0.5 x x) (* d (+ (- 1 v) (Math/log v))))))
                (* d v) (recur)))
            (recur)))))))

(defn spawn [parent]
  (let [s (long-array (repeatedly 4 #(word parent)))
        weights (mapv #(gamma s %) [0.08 0.8 0.12 2.2])
        total (reduce + weights)
        floats (mapv #(gamma s (cond (= % 16) 4.0 (<= 9 % 13) 0.125 :else 0.25)) (range 17))
        sum (reduce + floats)]
    ;; Floating-point parameters are sampled even for integer-only cases.
    {:state s :float-weights (mapv #(/ % sum) floats) :weights (mapv #(/ % total) weights)}))

(defn coin [{:keys [state]} p]
  (let [threshold (.longValue (BigDecimal. (double (* p 18446744073709551616.0))))]
    (neg? (Long/compareUnsigned (word state) threshold))))

(defn index [{:keys [state]} n]
  (let [product #(* n (unsigned-bit-shift-right (word state) 32))
        x (product)
        y (if (> (bit-and x 0xffffffff) (- 4294967296 n))
            (+ x (unsigned-bit-shift-right (product) 32)) x)]
    (unsigned-bit-shift-right y 32)))

(defn fraction [rng] (unit (:state rng)))
(defn octet [rng] (unchecked-byte (unsigned-bit-shift-right (word (:state rng)) 32)))

(defn- pick [s pool]
  (nth (seq pool) (index {:state s} (count pool))))

(defn pow2 [i] (bigint (.shiftLeft BigInteger/ONE i)))
(defn width [n] (.bitLength (biginteger n)))

(def ^:private special
  (into (sorted-set)
        (concat (range -8 9)
                (mapcat (fn [x] [x (dec x) (- x) (- 1 x)]) (map pow2 (range 4 14)))
                (mapcat (fn [x] [(- x) (dec x)]) (map pow2 [15 31 63])))))

(def ^:private diffuse
  (into (sorted-set)
        (for [n (concat (map pow2 (range 16 66))
                        (take 15 (iterate #(*' 10 %) 100000))
                        (drop 8 (reductions *' (range 1 21)))
                        [510510 6469693230 304250263527210 32589158477190044730N])
              d [-1 0 1] sign [-1 1]]
          (*' sign (+' n d)))))

(def ^:private edge 0.4544300216602538)
(def ^:private beta 0.09113995667949251)
(def ^:private alpha 1.5128493557095921)
(def ^:private right 0.6996197804195076)
(def ^:private ln2 (Math/log 2))

(defn- cdf [^double x]
  (if (<= (Math/abs x) 256)
    (+ edge (* beta (/ (+ x 256) 512)))
    (let [v (+ 1 (Math/abs x)) e (Math/getExponent v)
          z (/ (+ e (/ (Math/log (Math/scalb v (int (- e)))) ln2)) 13)
          y (+ 0.5 (* (Math/copySign 0.5 x) (/ z (Math/sqrt (+ 2 (* z z))))))]
      (if (neg? x) (* alpha y) (+ edge beta (* alpha (- y right)))))))

(defn- sample [s a b]
  (let [u (+ a (* (unit s) (- b a)))
        x (double
           (if (< edge u (+ edge beta))
             (+ -256 (* 512 (/ (- u edge) beta)))
             (let [p (if (<= u edge) (/ u alpha) (+ right (/ (- u edge beta) alpha)))
                   y (* 13.0 (/ (- (* 2 p) 1) (Math/sqrt (* 2 p (- 1 p)))))]
               (Math/copySign (Math/expm1 (* (Math/abs y) ln2)) y))))
        n (bigint (BigDecimal. x))]
    (if (>= (Math/abs (- x (double n))) 0.5) (+ n (if (pos? x) 1 -1)) n)))

(defn- uniform [s n]
  (let [unsigned #(let [x (word s)] (if (neg? x) (+ (pow2 64) x) x))
        product #(* n (+ (unsigned) (* (pow2 64) (unsigned))))
        x (product) size (pow2 128)]
    (quot (if (> (mod x size) (- size n)) (+ x (quot (product) size)) x) size)))

(defn- large [s lo hi]
  (let [center (max lo (min 0 hi)) left (- center lo) right (- hi center)
        span (max left right)
        upper (cdf (+ 0.5 (min Double/MAX_VALUE (double span))))
        bits (min (width span) (width (sample s (cdf -0.5) upper)))
        n (if (zero? bits) 0
            (let [floor (pow2 (dec bits)) room (min (dec floor) (- span floor))
                  k (width room)]
              (loop []
                (let [x (mod (reduce + 0 (for [i (range 0 k 8)]
                                           (* (pow2 i) (bit-and 255 (unsigned-bit-shift-right (word s) 32)))))
                             (pow2 k))]
                  (if (> x room) (recur) (+ floor x))))))]
    (if (and (<= n left) (or (> n right) (neg? (word s)))) (- center n) (+ center n))))

(defn draw [{s :state [a b c] :weights} lo hi]
  (if (= lo hi) lo
    (let [lo (bigint lo) hi (bigint hi) span (- hi lo)
          big (> (max (width lo) (width hi)) 127)
          u (unit s) within #(subseq % >= lo <= hi)
          sp (within special)
          pool (if (and (not big) (< span 256))
                 (let [xs (into (sorted-set lo hi) (concat sp (within diffuse)))]
                   (when (< u (min 0.5 (* 0.01 (count xs)))) xs))
                 (cond
                   (< u a) (distinct [lo hi (inc lo) (dec hi)])
                   (and (< u (+ a b)) (seq sp)) sp
                   (< u (+ a b c))
                   (if big
                     (within (into (sorted-set)
                                   (for [i (range 1 (inc (min 128 (width span)))) sign [-1 1]]
                                     (* sign (pow2 i)))))
                     (within diffuse))))]
      (cond
        (seq pool) (pick s pool)
        big (large s lo hi)
        :else (let [lower (cdf (- (double lo) 0.5)) upper (cdf (+ (double hi) 0.5))]
                (if (< (- upper lower) 1e-13)
                  (+ lo (uniform s (inc span)))
                  (min hi (max lo (sample s lower upper)))))))))

(defn continuation [{:keys [state]} p]
  (>= (bit-and (word state) 255) (max 1 (min 255 (long (* 256 (- 1.0 p)))))))

(defn copy-span [root xs constraints groups]
  (let [group (pick root groups)
        i (pick root group)
        j (pick root (remove #{i} group))
        [[a b] [c d]] (sort [i j])]
    ;; Empty or incompatible spans spend an attempt but no direction word.
    (when (and (< a b) (< c d) (= (constraints a) (constraints c)))
      (if (<= d b)
        (into (subvec xs 0 c) (subvec xs a))
        (let [src (if (neg? (word root)) (subvec xs a b) (subvec xs c d))]
          (vec (concat (subvec xs 0 a) src (subvec xs b c) src (subvec xs d))))))))

(defn uniform64
  "Uniform integer in [lo, hi] using a 64-bit multiply and carry."
  [{:keys [state]} lo hi]
  (let [size (pow2 64) n (inc (- hi lo))
        product #(let [x (word state)] (*' n (if (neg? x) (+ size x) x)))
        x (product)
        high (quot (if (> (mod x size) (- size n)) (+ x (quot (product) size)) x) size)]
    (+ lo (long high))))

(defn leaf-target [rng maximum] (uniform64 rng 2 maximum))
(defn sign-bit [rng] (neg? (word (:state rng))))

(defn child [{:keys [state] :as parent}]
  (when parent
    (assoc parent :state (long-array (repeatedly 4 #(word state))))))
