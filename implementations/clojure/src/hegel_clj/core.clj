(ns hegel-clj.core
  (:refer-clojure :exclude [let])
  (:require [aufheben.clones :as clones]
            [clojure.core :as c]
            [hegel-clj.generator :as g]
            [aufheben.counted :as counted]
            [aufheben.runner :as runner]))

(def ^:dynamic *test-case* nil)
(defn- ensure-open [tc]
  (when-not (and tc @(:open tc)) (throw (IllegalStateException. "inactive test case"))))

(defn draw!
  ([gen] (draw! nil gen))
  ([label gen] (draw! *test-case* label gen))
  ([tc label gen]
   (ensure-open tc)
   (c/let [x ((:sample gen) tc)]
     (vswap! (:draws tc) conj x)
     (when label (vswap! (:labels tc) assoc label x))
     x)))

(defn assume!
  ([condition] (assume! *test-case* condition))
  ([tc condition]
   (ensure-open tc)
   (when-not condition (throw (ex-info "rejected" {::reject true})))))

(defn final?
  ([] (final? *test-case*))
  ([tc] (= :final (:phase tc))))

(defmacro let [bindings & body]
  (assert (even? (count bindings)))
  `(c/let [~@(mapcat (fn [[lhs rhs]]
                      [lhs `(c/let [v# ~rhs] (if (g/generator? v#) (draw! ~(pr-str lhs) v#) v#))])
                    (partition 2 bindings))]
     ~@body))

(defn test-fn! [opts body]
  (runner/test-fn! opts (fn [tc] (binding [*test-case* tc] (body tc)))))

(defmacro test! [opts & body] `(test-fn! ~opts (fn [tc#] ~@body)))
(defn sample [opts gen]
  (c/let [out (volatile! [])]
    (test! (if (integer? opts) {:test-cases opts} opts) (vswap! out conj (draw! gen)))
    @out))

(defn draw-counted!
  "Draw a count from zero through maximum and return that many integers.
  With sized? true each element is bounded by maximum divided by the count."
  ([maximum] (draw-counted! maximum false))
  ([maximum sized?] (counted/draw! *test-case* draw! maximum sized?)))

(defn clone!
  "Create a child with a private choice stream for the current callback."
  ([] (clone! *test-case*))
  ([parent] (ensure-open parent) (clones/child! parent)))
