;; Adapted from aphyr/hegel-clj. Copyright © 2026 Kyle Kingsbury.
;; EPL-2.0. See ../../NOTICE for the revision, license and local changes.
(ns hegel-clj.core
  (:refer-clojure :exclude [let])
  (:require [aufheben.clones :as clones]
            [clojure.core :as c]
            [hegel-clj.generator :as g]
            [aufheben.counted :as counted]
            [aufheben.runner :as runner]))

(def ^:dynamic *test-case*
  "It's convenient to have an implicitly bound test case, so one can simply
  call (draw! generator) instead of threading the test case through."
  nil)

(defn test-fn! [opts body]
  (runner/test-fn! opts (fn [tc] (binding [*test-case* tc] (body tc)))))

(defmacro test!
  "Main entry point for running tests. This is the macro form of test-fn!;
  takes a body, rather than a function."
  [opts & body]
  `(test-fn! ~opts (bound-fn ~'case [~'_] ~@body)))

(defn- ensure-open [tc]
  (when-not (and tc @(:open tc)) (throw (IllegalStateException. "inactive test case"))))

(defn assume!
  "Rejects the current test case unless the given condition holds."
  ([condition]
   (assume! *test-case* condition))
  ([test-case condition]
   (ensure-open test-case)
   (when-not condition (throw (ex-info "rejected" {::reject true})))))

(defn draw!
  "Given a generator, draws a randomly selected value. Optionally takes a
  label, which will be used to describe the value in the final output. For
  example:

      (draw! (g/float))
      (draw! \"bools\" (g/vector (g/boolean)))
      (draw! test-case \"names\" (g/set (g/string)))"
  ([gen]
   (draw! *test-case* nil gen))
  ([label gen]
   (draw! *test-case* label gen))
  ([test-case, label, gen]
   (ensure-open test-case)
   (c/let [x ((:sample gen) test-case)]
     (vswap! (:draws test-case) conj x)
     (when label (vswap! (:labels test-case) assoc label x))
     x)))

(defmacro let
  "Like Clojure's let, but when a right-hand side is a Generator, draws a value
  using hegel-clj.core/draw!. This lets you mix generators and regular values.
  For example:

      (h/let [a (gen/integer) ; Drawn randomly by hegel-clj
              b (+ a 2)]      ; Evaluated as normal
        ...)"
  [binding-forms & body]
  (assert (even? (count binding-forms)))
  (c/let [tmp-lhs (gensym 'lhs)]
    `(c/let [~@(mapcat (fn [[lhs rhs]]
                         ; We expand (let [a x] into
                         ; (let [lhs123 x
                         ;       a (if (instance? Generator lhs123)
                         ;            (draw! lhs123)
                         ;            lhs123)]
                         `[~tmp-lhs ~rhs
                           ~lhs (if (g/generator? ~tmp-lhs)
                                  (draw! ~(pr-str lhs) ~tmp-lhs)
                                  ~tmp-lhs)])
                       (partition 2 binding-forms))]
      ~@body)))

(defn sample
  "Samples up to `n` values from the provided generator. Helpful for debugging
  generators. Can either take a number of values, or a map passed to `test!`,
  which is helpful if you want to pass a deterministic seed etc."
  [n-or-opts gen]
  (c/let [out (atom [])
        test-opts (if (integer? n-or-opts)
                    {:test-cases n-or-opts}
                    n-or-opts)]
    (test! test-opts
           (swap! out conj (draw! gen)))
    @out))

;; Final phase

(defn final?
  "Is Hegel in the final phase of a test?"
  ([]
   (final? *test-case*))
  ([test-case]
   (= :final (:phase test-case))))

(defn draw-counted!
  "Draw a count from zero through maximum and return that many integers.
  With sized? true each element is bounded by maximum divided by the count."
  ([maximum] (draw-counted! maximum false))
  ([maximum sized?] (counted/draw! *test-case* draw! maximum sized?)))

(defn clone!
  "Create a child with a private choice stream for the current callback."
  ([] (clone! *test-case*))
  ([parent] (ensure-open parent) (clones/child! parent)))
