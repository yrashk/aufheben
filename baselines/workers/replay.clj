;; Identical generator, predicate, Java dependency and Rust binary on both paths.
(require '[hegel-clj.core :as h] '[hegel-clj.generator :as g])
(import '[dev.hegel Database Hegel Reporter Settings])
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
  (println "Java" expected (.status direct) "Clojure" @observed (:status result))
  (when-not (= [10] expected @observed) (System/exit 1)))
