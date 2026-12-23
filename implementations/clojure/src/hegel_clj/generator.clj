(ns hegel-clj.generator
  (:refer-clojure :exclude [boolean long vector set filter])
  (:require [aufheben.stream :as stream]
            [aufheben.recursion :as recursion]))

(defrecord Generator [sample])
(defn generator? [g] (instance? Generator g))
(defn composite-fn [f] (->Generator f))
(defmacro composite [& body] `(composite-fn (fn [tc#] ~@body)))

(defn- grouped [label sample]
  (assoc (->Generator
          (fn [{:keys [nodes spans] :as tc}]
            (let [start (count @nodes) slot (count @spans)]
              (vswap! spans conj nil)
              (try (sample tc)
                   (finally
                     ;; Abandoned recursive branches also participate in span copying.
                     (vswap! spans assoc slot [label [start (count @nodes)]]))))))
         :shape label))

(defn just [x] (grouped :constant (constantly x)))
(defn fmap [f g] (grouped :mapped (comp f (:sample g))))
(defn bind [f g] (->Generator (fn [tc] ((:sample (f ((:sample g) tc))) tc))))

(defn- choice [{:keys [nodes tape rng phase]} kind constraints forced valid generate repair]
  (let [i (count @nodes)
        ;; A generated prefix may change the length and types of later fields.
        ;; Actual replay requires a compatible recorded choice at each step.
        v (cond
            (nil? tape) (generate rng)
            (not= phase :generate) (get tape i)
            (>= i (count tape)) (generate rng)
            (valid (tape i)) (tape i)
            :else repair)]
    (when-not (valid v) (throw (ex-info "choice did not reproduce" {::invalid true})))
    (vswap! nodes conj {:type kind :value v :constraints constraints :was_forced forced})
    v))

(defn boolean
  ([] (boolean 0.5))
  ([p]
   (when-not (<= 0 p 1) (throw (IllegalArgumentException. "invalid probability")))
   (let [p (double p) forced (or (zero? p) (= p 1.0))
         raw (grouped :bool
               #(choice % "boolean" {:p p} forced
                        (fn [v] (and (boolean? v) (or (not forced) (= v (= p 1.0)))))
                        (fn [rng] (cond forced (= p 1.0) rng (stream/coin rng p) :else false))
                        (pos? p)))]
     (grouped :boolean (:sample raw)))))

(defn- raw-integer [lo hi dependent?]
  (when-not (and (integer? lo) (integer? hi) (<= lo hi))
    (throw (IllegalArgumentException. "invalid integer bounds")))
  (let [center (min hi (max lo 0))
        repair (cond dependent? center (< center hi) (inc' center)
                     (> center lo) (dec' center) :else center)]
    (grouped :int
      #(choice % "integer" {:min_value lo :max_value hi :shrink_towards 0 :weights nil}
               false (fn [v] (and (integer? v) (<= lo v hi)))
               (fn [rng] (if rng (stream/draw rng lo hi) center)) repair))))

(defn wide-integer [lo hi] (grouped :integer (:sample (raw-integer lo hi false))))
(defn dependent-integer [lo hi] (grouped :integer (:sample (raw-integer lo hi true))))

(defn- bounded [cast lo hi]
  (let [raw (raw-integer (cast lo) (cast hi) false)]
    (grouped :integer (comp cast (:sample raw)))))

(defn long
  ([] (long {}))
  ([{:keys [min max]}] (long (or min Long/MIN_VALUE) (or max Long/MAX_VALUE)))
  ([lo hi] (bounded clojure.core/long lo hi)))

(defn integer
  ([] (integer {}))
  ([{:keys [min max]}] (integer (or min Integer/MIN_VALUE) (or max Integer/MAX_VALUE)))
  ([lo hi] (bounded int lo hi)))

(defn tuple [& gens]
  (grouped [:tuple (mapv :shape gens)]
           (fn [tc] (mapv #((:sample %) tc) gens))))

(defn sampled-from [xs]
  (let [values (vec xs) index (:sample (raw-integer 0 (dec (count values)) false))]
    (grouped :sample #(values (index %)))))

(defn one-of [gens]
  (let [parts (vec gens) index (:sample (raw-integer 0 (dec (count parts)) false))]
    (grouped [:branch (mapv :shape parts)] (fn [tc] ((:sample (parts (index tc))) tc)))))

(defn- interrupt! []
  (throw (ex-info "generator exhausted its retries" {::invalid true})))

(defn filter [pred gen]
  (let [attempt (grouped :attempt (:sample gen))]
    (grouped :filter
      (fn [tc]
        (loop [remaining 3]
          (when (zero? remaining) (interrupt!))
          (let [x ((:sample attempt) tc)]
            (if (pred x) x (recur (dec remaining)))))))))

(defn- more? [tc lo hi p i stop?]
  (if (= lo hi) (< i hi)
    (let [required (< i lo) forced (or required stop? (= i hi))]
      (choice tc "boolean" {:p p} forced
              #(and (boolean? %) (or (not forced) (= % required)))
              #(cond forced required % (stream/continuation % p) :else false)
              (and (not stop?) (< i hi))))))

(defn vector [{:keys [size min-size max-size unique?]} gen]
  (let [lo (or min-size size 0) hi (or max-size size)]
    (when-not (and (integer? lo) (integer? hi) (<= 0 lo hi Integer/MAX_VALUE))
      (throw (IllegalArgumentException. "requires valid bounded size")))
    (let [gap (min (max lo 5) (/ (- hi lo) 2.0))
          p (- 1.0 (/ 1.0 (+ 2.0 gap)))]
      (grouped [:vector (:shape gen)]
        (fn [tc]
          (when (and (not unique?) (empty? @(:nodes tc)) (= :integer (:shape gen)))
            (vreset! (:vector-size tc) [lo hi]))
          (loop [xs [] seen #{} retries 0]
            (let [i (count xs)
                  stop? (> retries (max 3 (* 2 i)))]
              (when (and stop? (< i lo)) (interrupt!))
              (if (more? tc lo hi p i stop?)
                (let [x ((:sample gen) tc)]
                  (if (contains? seen x)
                    (recur xs seen (inc retries))
                    (recur (conj xs x) (if unique? (conj seen x) seen) retries)))
                xs))))))))

(defn set [opts gen]
  (let [items (vector (assoc opts :unique? true) gen)]
    (->Generator (comp clojure.core/set (:sample items)))))

(defn- selection [kind {:keys [size min-size max-size]} population value-gen]
  (let [items (vec population) n (count items)
        lo (or min-size size 0) hi (or max-size size n)]
    (when-not (and (integer? lo) (integer? hi) (<= 0 lo hi n))
      (throw (IllegalArgumentException. "invalid selection size")))
    (when (and (= kind :dictionary)
               (or (not (generator? value-gen)) (not= n (count (distinct items)))))
      (throw (IllegalArgumentException. "dictionary requires distinct keys and a value generator")))
    (let [p (- 1.0 (/ 1.0 (+ 2.0 (min (max lo 5) (/ (- hi lo) 2.0)))))]
      (grouped [kind (:shape value-gen)]
        (fn [tc]
          ;; Keep positions distinct until the final projection. Exhausting
          ;; the population ends the draw without a trailing stop marker.
          (loop [left (vec (range n)) picked []]
            (if (and (seq left) (more? tc lo hi p (count picked) false))
              (let [i ((:sample (raw-integer 0 (dec (count left)) false)) tc)
                    pos (left i)
                    entry (if value-gen [(items pos) ((:sample value-gen) tc)] pos)]
                (recur (into (subvec left 0 i) (subvec left (inc i))) (conj picked entry)))
              (case kind
                :dictionary (into {} picked)
                :subsequence (mapv items (sort picked))
                :permutation (mapv items picked)))))))))

(defn permutation "Draw every position once in selection order." [xs]
  (selection :permutation {:size (count xs)} xs nil))

(defn subsequence "Sample positions and restore their source order." [opts xs]
  (selection :subsequence opts xs nil))

(defn dictionary "Draw keys without replacement, drawing a value after each key."
  [opts keys value-gen]
  (selection :dictionary opts keys value-gen))

(defn- leaf-target [tc maximum]
  ((:sample
    (grouped :int
      #(choice % "integer" {:min_value 2 :max_value maximum :shrink_towards 0 :weights nil}
               false (fn [x] (and (integer? x) (<= 2 x maximum)))
               (fn [rng] (if rng (stream/leaf-target rng maximum) 2)) (min 3 maximum)))) tc))

(defn recursive
  "Generate a leaf or a branch built from a generator of smaller children."
  ([leaf branch] (recursive {} leaf branch))
  ([{:keys [max-depth max-leaves] :or {max-depth 32 max-leaves 100}} leaf branch]
   (when-not (and (integer? max-depth) (<= 0 max-depth Integer/MAX_VALUE)
                  (integer? max-leaves) (<= 0 max-leaves Long/MAX_VALUE)
                  (generator? leaf) (ifn? branch))
     (throw (IllegalArgumentException. "invalid recursive generator")))
   (grouped :recursive
     (fn [tc]
       (let [decision (fn [p forced generate]
                        ((:sample (grouped :bool
                                    ;; The node count advances the tape cursor even if
                                    ;; a forced stop ignores its slot or fills a missing one.
                                    #(choice (if forced (assoc % :tape nil) %) "boolean" {:p p} forced
                                             (fn [x] (and (boolean? x) (or (not forced) (false? x))))
                                             generate (not forced)))) tc))
             choose? (fn [p]
                       (decision p (zero? p) #(if (and % (pos? p)) (stream/coin % p) false)))
             target (if (and (>= max-leaves 2) (choose? 0.75)) (leaf-target tc max-leaves) 1)]
         (recursion/draw max-depth max-leaves target choose?
                         #((:sample leaf) tc)
                         (fn [child]
                           (let [g (branch (grouped :recursive (fn [_] (child))))]
                             ((:sample g) tc)))
                         (fn [again forced]
                           (decision 0.5 forced #(if (and % (not forced)) again false)))))))))
