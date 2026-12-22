(ns aufheben.runner
  (:require [clojure.core :as c]
            [aufheben.stream :as stream]
            [aufheben.tape :as tape]
            [aufheben.shrink :as shrink]))

(defn- invoke [body observe phase rng tape eligible]
  (c/let [tc {:vector-size (volatile! nil) :rng rng :phase phase :labels (volatile! {}) :nodes (volatile! []) :draws (volatile! [])
              :tape tape :open (volatile! true)}
          error (try (body tc) nil
                     (catch Exception e e)
                     (catch AssertionError e e)
                     (finally (vreset! (:open tc) false)))
          verdict (cond (:hegel-clj.core/reject (ex-data error)) :reject
                        (:hegel-clj.generator/invalid (ex-data error)) :interrupted
                        error :fail :else :pass)
          nodes @(:nodes tc) draws @(:draws tc)]
    (when observe
      (observe (cond-> {:phase (name phase) :draws draws :verdict (name verdict)
                        :choice_nodes (when-not (= phase :unreported) nodes)}
                 (= phase :shrink) (assoc :accepted (and eligible (= :fail verdict))))))
    {:vector-size @(:vector-size tc) :verdict verdict :nodes nodes :draws @(:labels tc) :exception error}))

(defn- finish [run initial]
  (c/let [values (mapv :value (:nodes initial))
          {:keys [type constraints value]} (first (:nodes initial))
          confirm (fn [phase xs]
                    (c/let [r (run phase nil xs false)]
                      (when-not (and (= :fail (:verdict r)) (= xs (mapv :value (:nodes r))))
                        (throw (ex-info (str "unstable failure " xs " " (:nodes r) " " (:exception r)) {})))
                      r))]
    (dotimes [_ 5] (confirm :unreported values))
    (confirm :final
      (cond
        (and (= 2 (:vector-size initial) (count values)) (= type "integer")
             (zero? (:min_value constraints))
             (apply = (map :constraints (:nodes initial))))
        (shrink/pair (:max_value constraints) values
                     (fn [xs eligible] (= :fail (:verdict (run :shrink nil xs eligible)))))
        (and (= 1 (count values)) (= type "integer"))
        [(shrink/integer (:min_value constraints) (:max_value constraints) value
                         (fn [x eligible]
                           (let [coarse (and (zero? (:min_value constraints)) (<= value 10) (zero? x))]
                             (= :fail (:verdict (run :shrink nil [x] (and eligible (not coarse))))))))]
        :else values))))

(defn- failure [r]
  {:passed? false :status :failed :health-check-failed? false
   :failures [(assoc (select-keys r [:draws :exception])
                     :reproduce-blob (tape/encode (map :value (:nodes r))) :caveat nil)]})

(defn- problem [message health]
  {:passed? false :status :error :error message :health-check-failed? health :failures []})

(defn- mutation [root pending seen]
  (loop []
    (when-let [[xs n] @pending]
      (vswap! pending (fn [_] (when (> n 1) [xs (dec n)])))
      (c/let [candidate (stream/copy-element root xs)]
        (if (contains? @seen candidate) (recur) candidate)))))

(defn test-fn! [{:keys [test-cases seed reproduce-failure suppress-health-checks observe]
                 :or {test-cases 100}} body]
  (when-not (pos-int? test-cases) (throw (IllegalArgumentException. "invalid budget")))
  (c/let [run (partial invoke body observe)
          root (stream/root (or seed (.nextLong (java.util.concurrent.ThreadLocalRandom/current))))
          pending (volatile! nil) seen (volatile! #{})
          suppress (some #{:filter-too-much} suppress-health-checks)
          pass {:passed? true :status :passed :health-check-failed? false :failures []}]
    (if reproduce-failure
      (c/let [r (run :final nil (tape/decode reproduce-failure) false)]
        (if (= :fail (:verdict r)) (failure r) (problem "Did not reproduce" false)))
      (loop [valid 0 rejected 0]
        (if (>= valid test-cases) pass
          (c/let [prefix (mutation root pending seen)
                  rng (when (or (= 1 test-cases) (pos? (+ valid rejected))) (stream/spawn root))
                  r (run :generate rng prefix false)]
            (case (:verdict r)
              :pass (c/let [xs (mapv :value (:nodes r))]
                      (when (and (> (count xs) 1) (every? integer? xs)
                                 (or (= (count xs) (:vector-size r))
                                     (apply = (map :constraints (:nodes r)))))
                        (vswap! seen conj xs)
                        (when (and (nil? prefix) (>= valid 9))
                          (vreset! pending [xs 5])))
                      (if (empty? xs) pass (recur (inc valid) rejected)))
              :reject (cond
                        (and (not suppress) (< valid 10) (>= (inc rejected) 50))
                        (problem "Filter too much" true)
                        (> (inc rejected) (+ 458 (* 100 valid)))
                        (if (zero? valid) (problem "Unsatisfiable" false) pass)
                        :else (recur valid (inc rejected)))
              :fail (failure (finish run r))
              :interrupted (throw (:exception r)))))))))
