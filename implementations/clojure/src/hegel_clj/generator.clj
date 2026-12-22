(ns hegel-clj.generator
  (:refer-clojure :exclude [boolean long vector])
  (:require [aufheben.stream :as stream]))

(defrecord Generator [sample])
(defn generator? [g] (instance? Generator g))
(defn composite-fn [f] (->Generator f))
(defmacro composite [& body] `(composite-fn (fn [tc#] ~@body)))
(defn just [x] (->Generator (constantly x)))
(defn fmap [f g] (->Generator (comp f (:sample g))))
(defn bind [f g] (->Generator (fn [tc] ((:sample (f ((:sample g) tc))) tc))))

(defn- choice [{:keys [nodes tape rng phase]} kind constraints forced valid generate]
  (let [v (if tape (get tape (count @nodes)) (generate rng))
        ;; A copied bound can invalidate a later dependent choice.
        v (if (and tape (= phase :generate) (= kind "integer") (not (valid v)))
            (generate nil) v)]
    (when-not (valid v) (throw (ex-info "choice did not reproduce" {::invalid true})))
    (vswap! nodes conj {:type kind :value v :constraints constraints :was_forced forced})
    v))

(defn boolean
  ([] (boolean 0.5))
  ([p]
   (when-not (<= 0 p 1) (throw (IllegalArgumentException. "invalid probability")))
   (let [p (double p) forced (or (zero? p) (= p 1.0))]
     (->Generator
      #(choice % "boolean" {:p p} forced
               (fn [v] (and (boolean? v) (or (not forced) (= v (= p 1.0)))))
               (fn [rng] (cond forced (= p 1.0) rng (stream/coin rng p) :else false)))))))

(defn wide-integer [lo hi]
  (when-not (and (integer? lo) (integer? hi) (<= lo hi))
    (throw (IllegalArgumentException. "invalid integer bounds")))
  (->Generator
   #(choice % "integer" {:min_value lo :max_value hi :shrink_towards 0 :weights nil}
            false (fn [v] (and (integer? v) (<= lo v hi)))
            (fn [rng] (if rng (stream/draw rng lo hi) (min hi (max lo 0)))))))

(defn long
  ([] (long {}))
  ([{:keys [min max]}] (long (or min Long/MIN_VALUE) (or max Long/MAX_VALUE)))
  ([lo hi] (fmap clojure.core/long (wide-integer (clojure.core/long lo) (clojure.core/long hi)))))

(defn integer
  ([] (integer {}))
  ([{:keys [min max]}] (integer (or min Integer/MIN_VALUE) (or max Integer/MAX_VALUE)))
  ([lo hi] (fmap int (wide-integer (int lo) (int hi)))))

(defn vector [{:keys [size min-size max-size unique?]} gen]
  (let [lo (or min-size size) hi (or max-size size)]
    (when-not (and (nat-int? lo) (= lo hi) (not unique?))
      (throw (IllegalArgumentException. "requires a fixed size and nonunique elements")))
    (->Generator
     (fn [tc]
       (let [outer (empty? @(:nodes tc))
             xs (mapv (fn [_] ((:sample gen) tc)) (range lo))]
         (when outer (vreset! (:vector-size tc) lo))
         xs)))))
