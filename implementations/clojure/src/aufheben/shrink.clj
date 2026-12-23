(ns aufheben.shrink
  (:require [aufheben.stream :as stream :refer [pow2 width]]))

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

(defn integer [lo hi initial evaluate & [deletion]]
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
      (loop [passes [#(smaller 0N) (or deletion (constantly nil)) #(when (neg? @best) (smaller (- @best)))
                     #(minimize (fn [] @best) magnitude smaller)
                     binary
                     #(let [old @best]
                        (binary)
                        (when (= old @best)
                          (let [y (- old (compare old 0))]
                            (when-not (contains? @seen y)
                              (vswap! seen assoc y (evaluate (decode y) false))))))
                     #(do (neighbor @best 1) (attempt true (if (> high (- low)) high low)))
                     mutate]]
        (let [groups (group-by run passes)]
          (when (seq (groups true)) (recur (concat (groups true) (groups false))))))
      (decode @best))))

(defn pair [hi initial evaluate]
  ;; Fixed vectors have no continuation bits. Only complete attempts
  ;; participate in the cache. Short tapes can interrupt the draw twice.
  (let [hi (bigint hi) start (mapv bigint initial)
        improvements (volatile! 0)
        best (volatile! start) checkpoint (volatile! start)
        changed (volatile! #{}) seen (volatile! {start true})]
    (letfn [(value [i] (@best i))
            (attempt [mode xs]
              (let [better (neg? (compare xs @best))
                    eligible (and better (not= mode :inspect))]
                (when (and (< @improvements 500) (or better (not= mode :reduce)) (every? #(<= 0 % hi) xs))
                  (when-not (contains? @seen xs)
                    (vswap! seen assoc xs (evaluate xs eligible)))
                  (when (and eligible (@seen xs))
                    (vswap! improvements inc)
                    (vreset! best xs)
                    (doseq [i [0 1] :when (not= (xs i) (@checkpoint i))]
                      (vswap! changed conj i))
                    true))))
            (put [i mode x]
              (or (= x (value i)) (attempt mode (assoc @best i x))))
            (lower []
              (let [[a b] @best]
                (search #(and (<= % (min a b)) (attempt :reduce [(- a %) (- b %)])))))
            (offset []
              (when (and (= 2 (count @changed)) (every? pos? @best))
                (lower)
                (vreset! changed #{})
                (vreset! checkpoint @best)))
            (duplicates []
              (let [[a b] @best]
                (when (and (= a b) (pos? a))
                  (attempt :reduce [0N 0N])
                  (search #(let [x (quot a (pow2 %))] (attempt :reduce [x x])))
                  (doseq [step [2 1]]
                    (search #(let [x (- (value 0) (* step %))] (attempt :reduce [x x])))))))
            (binary []
              (stabilize #(deref best)
                (fn []
                  (doseq [i [0 1]]
                    (minimize #(value i)
                              #(when (put i :reduce %) (offset) true)
                              #(put i :reduce %))))))
            (redistribute []
              (stabilize #(deref best)
                (fn []
                  (let [[a b] @best total (+ a b)]
                    (when-not (attempt :reduce [0N total])
                      (bisect 0N a #(not (attempt :reduce [% (- total %)])))))))
              (lower)
              (let [[a b] @best]
                (when (pos? a)
                  (doseq [x [0N (dec a)]]
                    (attempt :reduce [x b])
                    (when-not (some #(attempt :reduce [x (+ b %)]) [1 2 4])
                      (doseq [k (take-while #(<= % (min hi 128)) (iterate #(* 2 %) 1N))]
                        (attempt :reduce [x (dec k)])
                        (attempt :reduce [x k]))
                      (attempt :reduce [x hi]))))))
            (zeros [] (doseq [i [0 1]] (put i :reduce 0N)))]
      (doseq [i [0 1] :when (<= (value i) 10)] (put i :inspect 0N))
      (attempt :reduce [0N 0N])
      (loop [early false]
        (let [original @best]
          (when early (binary))
          (stabilize #(deref best) duplicates)
          (zeros)
          (when (attempt :reduce [(value 1) (value 0)]) (zeros))
          (let [tail (value 1)]
            (when (and (< @improvements 500) (not-any? #(= tail (first %)) (keys @seen)))
              (dotimes [_ 2] (evaluate [tail] false))))
          (let [before @best
                _ (when-not early (binary))
                promote (not= before @best)]
            (doseq [i [0 1]] (bisect 0N (value i) #(not (put i :reduce %))))
            (offset)
            (redistribute)
            (doseq [i [0 1]]
              (put i :probe (inc (value i)))
              (put i :probe hi))
            (doseq [i [0 1] :let [x (value i)] d (range 1 6)]
              (put i :probe (+ x d))
              (put i :probe (- x d)))
            (when (not= original @best) (recur promote)))))
      @best)))

;; Variable vectors are ordered by length, then by their nonnegative
;; elements. Continuation bits matter when a deletion cuts across spans.
(defn- tape [xs]
  (conj (into [] (mapcat #(vector true %) xs)) false))

(defn- cut [xs i n]
  (into (subvec xs 0 i) (subvec xs (+ i n))))

(defn- positive-choice? [v]
  (if (boolean? v) v (pos? v)))

(defn- repeat-cuts [ts low high]
  ;; A repeated window proposes removing the choices between its starts.
  ;; Compare forced markers too, then probe distinct cuts from right to left.
  (let [forced? (fn [i] (and (even? i) (or (< i (* 2 low)) (= i (* 2 high)))))
        cuts (volatile! #{})]
    (doseq [width [4 3 2 1]]
      (reduce (fn [seen i]
                (let [window (subvec ts i (+ i width))
                      j (seen window)]
                  (when (and j (>= (- i j) 2)
                             (every? #(= (forced? (+ j %)) (forced? (+ i %))) (range width)))
                    (vswap! cuts conj [j i]))
                  (assoc seen window i)))
              {} (range (inc (- (count ts) width)))))
    (sort #(compare %2 %1) @cuts)))

(defn- chunk-probes [best low high raw]
  (let [ts (tape @best) n (count ts)]
    (doseq [k [5 4 3 2 1] i (range (inc (- n k)))]
      (raw (cut ts i k)))
    (doseq [k (range (min 8 (dec n)) 0 -1) i (range (- n k 1) -1 -1)]
      (let [shorter (cut ts i k)]
        (raw shorter)
        (when (and (pos? i) (positive-choice? (ts (dec i))))
          (raw (update shorter (dec i) #(if (true? %) false (dec %)))))))
    (doseq [[start end] (repeat-cuts ts low high)]
      (let [live (tape @best)]
        (when (<= end (count live)) (raw (cut live start (- end start)))))))
  (let [ts (tape @best) n (count ts)]
    (doseq [k (take-while pos? (iterate #(quot % 2) n))]
      (loop [i 0]
        (when (<= (+ i k) n)
          (if (positive-choice? (ts i))
            (do
              (when-not (or (and (= (+ i k) n) (= (count @best) high))
                            (some #(<= i (* 2 %) (dec (+ i k))) (range low)))
                (raw (reduce #(assoc %1 %2 (if (even? %2) false 0N)) ts (range i (+ i k)))))
              (recur (+ i k)))
            (recur (inc i))))))))

(defn- transfer [best hi attempt]
  (let [n (count @best)
        two (fn [i x j y] (and (<= y hi) (attempt (assoc @best i x j y))))]
    (stabilize (fn [] @best)
      (fn []
        (doseq [gap (range 1 (min n 8)) i (range (- n gap 1) -1 -1)]
          (let [j (+ i gap) total (+ (@best i) (@best j))]
            (when (not (two i 0N j total))
              (bisect 0N (@best i) #(not (two i % j (- total %)))))))))))

(defn- lower-together [best hi high attempt raw]
  (let [n (count @best) coordinated (> (reduce +' 0 @best) hi)
        two (fn [i x j y] (and (<= y hi) (attempt (assoc @best i x j y))))
        extend (fn [xs] (dotimes [_ 3] (raw (conj (pop (tape xs)) true))))]
    (when coordinated
      (doseq [i (range n) j (range (inc i) (min n (+ i 4)))]
        (let [x (@best i) y (@best j)]
          (search #(and (<= % (min x y)) (two i (- x %) j (- y %)))))))
    (when-not (and (> n 1) (< n high) (attempt (pop @best)))
      (if coordinated
        ;; Gaps count both the continuation marker and its element.
        (some identity
          (for [gap [1 2 3] i (range n)]
            (or (and (= gap 1) (attempt (subvec @best 0 i)))
                (let [x (@best i)]
                  (when (pos? x)
                    (some
                      (fn [v]
                        (if (= gap 2)
                          (when (< (inc i) n)
                            (let [j (inc i) y (@best j)]
                              (when-not (some #(two i v j (+ y %)) [1 2 4])
                                (doseq [k [1 2 4 8 16 32 64 128] :while (<= k hi)]
                                  (two i v j (dec k))
                                  (two i v j k))
                                (two i v j hi)))
                            nil)
                          (let [xs (assoc @best i v) size (+ i (if (= gap 1) 1 2))]
                            (when (= gap 1) (attempt xs))
                            (when (and (= size n) (< n high)) (extend xs))
                            (and (< size n) (attempt (subvec xs 0 size))))))
                      (distinct [0N (dec x)])))))))
        (when-not (some #(attempt (subvec @best 0 %)) (range 1 n))
          (doseq [x (distinct [0N (dec (peek @best))]) :when (>= x 0)]
            (let [xs (assoc @best (dec n) x)]
              (attempt xs)
              (when (< n high) (extend xs)))))))))

(defn variable [root low high hi initial evaluate]
  (let [hi (bigint hi) start (mapv bigint (take-nth 2 (rest initial)))
        best (volatile! start) checkpoint (volatile! start)
        changed (volatile! #{}) seen (volatile! {start true})
        partials (volatile! #{}) wins (volatile! 0)
        probability (- 1.0 (/ 1.0 (+ 2.0 (min (max 5 low) (/ (- high low) 2.0)))))]
    (letfn [(current [] @best)
            (value [i] (@best i))
            (indices [] (range (count @best)))
            (attempt
              ([xs] (attempt :reduce xs))
              ([mode xs]
               (let [better (neg? (compare xs @best))
                     eligible (and better (not= mode :inspect))]
                 (when (and (< @wins 500) (>= (count xs) low)
                            (or better (not= mode :reduce)) (every? #(<= 0 % hi) xs))
                   (when (or (= mode :extend) (not (contains? @seen xs)))
                     (when (= mode :probe) (stream/spawn root))
                     (vswap! seen assoc xs (evaluate (tape xs) eligible)))
                   (when (and eligible (@seen xs))
                     (vswap! wins inc)
                     (vreset! best xs)
                     (if (= (count xs) (count @checkpoint))
                       (doseq [i (indices) :when (not= (xs i) (@checkpoint i))]
                         (vswap! changed conj i))
                       (vreset! changed #{}))
                     true)))))
            (put [i mode x] (or (= x (value i)) (attempt mode (assoc @best i x))))
            (raw [ts]
              (loop [i 0 xs []]
                (cond
                  (>= i (count ts))
                  (let [prefix (cond-> (pop (tape xs)) (odd? i) (conj true))
                        n (count prefix)
                        matches #(= prefix (subvec % 0 n))]
                    ;; A known exhausted path predicts strict prefixes only.
                    (when-not (or (some #(and (>= (inc (* 2 (count %))) n) (matches (tape %))) (keys @seen))
                                  (some #(and (> (count %) n) (matches %)) @partials))
                      (vswap! partials conj prefix)
                      (evaluate prefix false)))
                  (odd? i) (recur (inc i) (conj xs (case (ts i) true 1N false 0N (ts i))))
                  (and (>= (count xs) low) (not (positive-choice? (ts i)))) (attempt xs)
                  :else (recur (inc i) xs))))
            (delete []
              (stabilize current
                (fn []
                  (loop [k 0 previous nil]
                    (when (< k (* 2 (count @best)))
                      (let [i (quot k 2) xs (cut @best i 1)]
                        (if (>= (count xs) low)
                          (do (attempt xs) (recur (inc k) previous))
                          (do (when (not= previous i) (raw (tape xs)))
                              (recur (inc k) i)))))))))
            (offset []
              (let [base @best active (filterv #(pos? (base %)) @changed)]
                (when (> (count active) 1)
                  (let [limit (apply min (map base active))]
                    (search (fn [k] (and (<= k limit)
                                        (attempt (reduce #(update %1 %2 - k) base active))))))
                  (vreset! changed #{})
                  (vreset! checkpoint @best))))
            (binary []
              (stabilize current
                (fn []
                  (doseq [i (indices)]
                    (minimize #(value i) #(when (put i :reduce %) (offset) true)
                              #(put i :reduce %))))))
            (group [places]
              (let [change (fn [v] (and (>= v 0) (attempt (reduce #(assoc %1 %2 v) @best places))))
                    i (first places)]
                (change 0N)
                (let [v (value i)] (search #(change (quot v (pow2 %)))))
                (doseq [d [2 1]] (search #(change (- (value i) (* d %)))))))
            (duplicates []
              (when (> (count @best) 1)
                (attempt [])
                (stabilize current
                  (fn []
                    (let [old @best]
                      (doseq [v (distinct old) :when (pos? v)
                              :let [places (filterv #(= (old %) v) (indices))]
                              :when (> (count places) 1)]
                        (group places)
                        (when (<= 3 (count places) 8)
                          (doseq [skip places :while (every? #(= (value %) v) places)]
                            (group (remove #{skip} places))))))))))
            (probe []
              (doseq [i (indices)]
                (put i :probe (inc (value i)))
                (put i :probe hi))
              (when (< 0 (count @best) high)
                (let [rng (stream/spawn root)]
                  (loop [xs @best]
                    (let [ys (conj xs (stream/draw rng 0 hi))]
                      (cond
                        (or (= (count ys) high) (not (stream/continuation rng probability)))
                        (attempt :extend ys)
                        (= (count ys) (+ 8 (count @best))) (evaluate (conj (pop (tape ys)) true) false)
                        :else (recur ys))))))
              (doseq [i (indices) d (range 1 6)]
                (put i :inspect (+ (value i) d))
                (put i :inspect (- (value i) d))))]
      (doseq [i (indices) :when (<= (value i) 10)] (put i :inspect 0N))
      (let [simplify (fn []
                       (when (pos? low) (attempt (vec (repeat low 0N))))
                       (stabilize current #(doseq [i (indices)] (put i :reduce 0N))))
            reorder #(when (> (count @best) 1) (attempt (vec (sort @best))))
            chunks #(when (> (count @best) 1) (chunk-probes best low high raw))
            halve #(stabilize current
                     (fn [] (doseq [i (indices)] (bisect 0N (value i) (fn [v] (not (put i :reduce v)))))))
            run (fn [pass]
                  (let [before @best]
                    (pass)
                    (cond (< (count @best) (count before)) :shorter
                          (not= before @best) :improved
                          :else :idle)))]
        ;; Keep the previous sweep's order within each progress class.
        (loop [passes [delete duplicates simplify reorder chunks binary halve offset
                       #(transfer best hi attempt)
                       #(when (seq @best) (lower-together best hi high attempt raw)) probe]]
          (let [{:keys [shorter improved idle]} (group-by run passes)]
            (if (or shorter improved)
              (recur (concat shorter improved idle))
              (tape @best))))))))

;; A nested pair has an independent span tree. Its deletions and probes
;; run through the whole parent callback, including interrupted prefixes.
(defn child-pair [nodes initial probe]
  (let [[a b] (mapv :constraints nodes)
        lower (bigint (:min_value a)) upper (bigint (:max_value a))
        origin (max lower (min 0N upper))
        reflect (if (neg? upper) - identity)
        restore #(+ origin (reflect %))
        lo (if (neg? upper) 0N (- lower origin))
        hi (if (neg? upper) (- upper lower) (- upper origin))
        second-hi (if (zero? origin) (bigint (:max_value b)) hi)
        limits [hi second-hi]
        best (volatile! (mapv #(reflect (- (bigint %) origin)) initial))
        seen (volatile! {@best true})
        changed (volatile! #{}) checkpoint (volatile! @best)
        paired (min (- lo) hi)
        position #(if (<= (abs %) paired) (rank %) (+ (abs %) paired))
        at (fn [j] (cond (> j (* 2 paired)) (if (or (zero? lo) (> hi (- lo))) (- j paired) (- paired j))
                         (odd? j) (inc (quot j 2))
                         :else (- (quot j 2))))]
    (letfn [(attempt [xs & [mode]]
              (let [better (neg? (compare (mapv rank xs) (mapv rank @best)))]
                (when (and (or better mode) (<= lo (xs 0) hi) (<= lo (xs 1) second-hi))
                  (when (or (= mode :continuation) (not (contains? @seen xs)))
                    (vswap! seen assoc xs (probe (mapv restore xs) better mode)))
                  (when (and better (@seen xs))
                    (vreset! best xs)
                    (doseq [i [0 1] :when (not= (xs i) (@checkpoint i))]
                      (vswap! changed conj i))
                    true))))
            (put [i x & [mode]] (or (= x (@best i)) (attempt (assoc @best i x) mode)))
            (neighbor [i delta x]
              (let [j (+ (position x) delta)]
                (when (<= 0 j (- (limits i) lo)) (put i (at j) :probe))))
            (offset []
              (when (and (= 2 (count @changed)) (not-any? zero? @best))
                (let [base @best limit (apply min (map abs base))]
                  (doseq [factor (if (neg? lo) [1 -1] [1])]
                    (search (fn [k] (and (<= k limit)
                                         (attempt (mapv #(* factor (- % (* k (compare % 0)))) base)))))))
                (vreset! changed #{})
                (vreset! checkpoint @best)))
            (groups []
              (let [[x y] @best]
                (when (and (= x y) (not (zero? x)))
                  (attempt [0N 0N])
                  (let [n (@best 0) d (compare n 0)]
                    (search #(let [v (* d (quot (abs n) (pow2 %)))] (attempt [v v])))
                    (doseq [step [2 1] :when (not (zero? (@best 0)))]
                      (search #(let [v (- (@best 0) (* d % step))] (attempt [v v]))))))))
            (zeros [] (doseq [i [0 1]] (put i 0N)))
            (reorder []
              (let [[x y] @best]
                (when (< (rank y) (rank x))
                  (if (<= x second-hi) (attempt [y x])
                    (some (fn [_] (attempt [y (min 1N second-hi)] :continuation)) [1 2])))))
            (deletions []
              (let [[x y] @best cut #(probe (mapv (fn [v] (restore (if (> v hi) (min 1N hi) v))) %) false :deletion)]
                (cut []) (cut [y]) (cut [x])
                (dotimes [_ 7] (cut []))
                (cut [y])))
            (signs [] (doseq [i [0 1]] (put i 0N) (when (neg? (@best i)) (put i (- (@best i))))))
            (binary []
              (doseq [i [0 1]]
                (minimize #(@best i)
                          #(when (or (put i %) (and (pos? %) (put i (- %)))) (offset) true)
                          #(put i (if (neg? (@best i)) (- %) %)))))
            (halve []
              (when-not (neg? upper)
                (doseq [i [0 1]] (bisect 0N (@best i) #(not (put i %))))))
            (transfer []
              (let [[x y] @best total (+ x y)]
                (when-not (or (zero? x) (attempt [0N total]))
                  (bisect 0N (abs x) #(let [v (* % (compare x 0))] (not (attempt [v (- total v)])))))))
            (together []
              (let [[x y] @best d (if (neg? x) 1 -1)]
                (search #(and (<= % (abs x)) (attempt [(+ x (* % d)) (+ y (* % d))])))))
            (bump []
              (let [[x y] @best j (position x) end (- second-hi lo)]
                (when (pos? j)
                  (when (neg? x) (attempt [(- x) (- y)]))
                  (doseq [v (distinct [0N (at (dec j))])]
                    (attempt [v y]) (attempt [v 0N])
                    (when-not (some #(let [k (+ (position y) %)] (and (<= k end) (attempt [v (at k)]))) [1 2 4])
                      (doseq [k [1 2 4 8 16 32 64 128] :while (<= k end)]
                        (attempt [v (at (dec k))]) (attempt [v (at k)]))
                      (attempt [v (at end)]))))))
            (shorten []
              (doseq [i [0 1]]
                (neighbor i 1 (@best i))
                (put i (at (- (limits i) lo)) :probe)))
            (mutate []
              (let [base @best]
                (doseq [i [0 1] k (range 1 6)]
                  (neighbor i k (base i)) (neighbor i (- k) (base i)))))
            (repeat-step [step] #(stabilize (fn [] @best) step))]
      (loop [passes [(repeat-step groups) (repeat-step zeros) reorder deletions
                     #(do (attempt [0N 0N]) (stabilize (fn [] @best) zeros))
                     signs (repeat-step binary) (repeat-step halve) offset (repeat-step transfer)
                     together bump shorten mutate]]
        (let [results (group-by (fn [step] (let [old @best] (step) (not= old @best))) passes)]
          (when (seq (results true)) (recur (concat (results true) (results false))))))
      (mapv restore @best))))
