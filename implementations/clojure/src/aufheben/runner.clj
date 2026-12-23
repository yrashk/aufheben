(ns aufheben.runner
  (:require [aufheben.clones :as clones]
            [clojure.core :as c]
            [aufheben.stream :as stream]
            [aufheben.tape :as tape]
            [aufheben.counted :as counted]
            [aufheben.shrink :as shrink]))

(defn- groups [spans]
  ;; The order is the order of entry, even when several spans start together.
  (let [by-label (group-by first spans)]
    (for [label (distinct (map first spans))
          :let [ranges (sort (distinct (map second (by-label label))))]
          :when (next ranges)]
      ranges)))

(defn- invoke [body observe phase rng tape eligible]
  (c/let [tc {:counted (volatile! nil) :spans (volatile! []) :vector-size (volatile! nil) :rng rng :phase phase :labels (volatile! {}) :nodes (volatile! []) :draws (volatile! [])
              :tape tape :open (volatile! true)}
          error (try (body tc) nil
                     (catch Exception e e)
                     (catch AssertionError e e)
                     (finally (vreset! (:open tc) false)))
          verdict (cond (:hegel-clj.core/reject (ex-data error)) :reject
                        (:hegel-clj.generator/invalid (ex-data error)) :interrupted
                        error :fail :else :pass)
          nodes (clones/snapshot @(:nodes tc)) draws @(:draws tc)]
    (when observe
      (observe (cond-> {:phase (name phase) :draws draws :verdict (name verdict)
                        :choice_nodes (when-not (= phase :unreported) nodes)}
                 (= phase :shrink) (assoc :accepted (and eligible (= :fail verdict))))))
    {:counted @(:counted tc) :spans @(:spans tc) :vector-size @(:vector-size tc) :verdict verdict :nodes nodes :draws @(:labels tc) :exception error}))

;; Numeric equality merges signed zeros and rejects NaNs even on exact replay.
(defn- tape-key [xs]
  (mapv #(if (double? %) [:float (Double/doubleToRawLongBits %)] %) xs))

(defn- finish [run root initial shrink?]
  (c/let [values (clones/values (:nodes initial))
          {:keys [type constraints value]} (first (:nodes initial))
          [low high] (:vector-size initial)
          elements (take-nth 2 (rest (:nodes initial)))
          limits (:constraints (first elements))
          confirm (fn [phase xs]
                    (c/let [r (run phase nil xs false)]
                      (when-not (and (= :fail (:verdict r)) (= (tape-key xs) (tape-key (clones/values (:nodes r)))))
                        (throw (ex-info (str "unstable failure " xs " " (:nodes r) " " (:exception r)) {})))
                      r))]
    (dotimes [_ (if shrink? 5 4)] (confirm :unreported values))
    (confirm :final
      (cond
        (not shrink?) values
        (= "clone" type)
        (clones/reduce-tree (:nodes initial)
                            (fn [xs eligible] (= :fail (:verdict (run :shrink nil xs eligible)))))
        (and (:counted initial) (= (count values) (inc value)))
        (counted/minimize root (:counted initial) values
                          (fn [xs eligible] (= :fail (:verdict (run :shrink nil xs eligible)))))
        (and low (< low high) (seq elements) (false? (peek values))
             (zero? (:min_value limits 1))
             (every? true? (take-nth 2 (pop values)))
             (every? #(and (= "integer" (:type %)) (= limits (:constraints %))) elements))
        (shrink/variable root low high (:max_value limits) values
                         (fn [xs eligible] (= :fail (:verdict (run :shrink nil xs eligible)))))
        (and (= 2 low high (count values)) (= type "integer")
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
                     :reproduce-blob (tape/encode (clones/values (:nodes r))) :caveat nil)]})

(defn- problem [message health]
  {:passed? false :status :error :error message :health-check-failed? health :failures []})

(defn- mutation [root pending seen]
  (loop []
    (when-let [[xs bounds spans n] @pending]
      (vswap! pending (fn [_] (when (> n 1) [xs bounds spans (dec n)])))
      (c/let [candidate (stream/copy-span root xs bounds spans)]
        (if (or (nil? candidate) (contains? @seen (tape-key candidate))) (recur) candidate)))))

(defn test-fn! [{:keys [test-cases seed reproduce-failure suppress-health-checks observe shrink?]
                 :or {test-cases 100 shrink? true}} body]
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
                  r (run :generate rng prefix false)
                  xs (clones/values (:nodes r))]
            (vswap! seen conj (tape-key xs))
            (case (:verdict r)
              :pass (do
                      (when (and (nil? prefix) (>= valid 9))
                        (when-let [gs (seq (groups (:spans r)))]
                          (vreset! pending [xs (mapv :constraints (:nodes r)) gs 5])))
                      (if (empty? xs) pass (recur (inc valid) rejected)))
              (:reject :interrupted) (cond
                        (and (not suppress) (< valid 10) (>= (inc rejected) 50))
                        (problem "Filter too much" true)
                        (> (inc rejected) (+ 458 (* 100 valid)))
                        (if (zero? valid) (problem "Unsatisfiable" false) pass)
                        :else (recur valid (inc rejected)))
              :fail (failure (finish run root r shrink?)))))))))
