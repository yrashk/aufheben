;; Identical generator, predicate, Java dependency and Rust binary on both paths.
(require '[hegel-clj.core :as h] '[hegel-clj.generator :as g])
(import '[dev.hegel Database Hegel HealthCheck Reporter RunStatus Settings])
(let [blob "AAEAAAAACgEAAAAK"
      observed (atom [])
      body (fn [tc]
             (let [n (.draw tc (g/long -100 100))]
               (swap! observed conj n)
               (when (>= n 10) (throw (ex-info "counterexample" {})))))
      settings (-> (Settings.) (.database (Database/disabled)) (.testCases 1)
                   (.seed 2) (.reproduceFailure blob))
      direct (Hegel/run (reify java.util.function.Consumer (accept [_ tc] (body tc)))
                        settings (Reporter/silent))
      expected @observed
      _ (reset! observed [])
      result (h/test-fn! {:database (Database/disabled) :seed 2 :test-cases 1
                          :reproduce-failure blob} body)]
  (println "Java" expected (str (.status direct)) "Clojure" @observed (:status result))
  ;; No filtering is needed. Just supplying a documented keyword should
  ;; reach the property and allow a passing test.
  (let [suppressed (-> (Settings.) (.database (Database/disabled)) (.testCases 1)
                       (.suppressHealthCheck (into-array HealthCheck [HealthCheck/FILTER_TOO_MUCH])))
        passing (fn [tc] (.draw tc (g/boolean)))
        control (Hegel/run (reify java.util.function.Consumer (accept [_ tc] (passing tc)))
                           suppressed (Reporter/silent))
        outcome (try
                  (:status (h/test-fn! {:database (Database/disabled) :test-cases 1
                                        :suppress-health-checks [:filter-too-much]} passing))
                  (catch IllegalArgumentException e (str e)))]
    (println "Suppression: Java" (str (.status control)) "Clojure" outcome)
    (when-not (and (= [10] expected @observed)
                   (= RunStatus/FAILED (.status direct)) (= :failed (:status result))
                   (= RunStatus/PASSED (.status control)) (= :passed outcome))
      (System/exit 1))))
