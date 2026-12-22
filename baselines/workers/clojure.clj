(require '[clojure.data.json :as json]
         '[hegel-clj.core :as h]
         '[hegel-clj.generator :as g])
(import '[dev.hegel Database Hegel Phase Reporter Settings]
        '[dev.hegel.lowlevel Libhegel])

(defn draws [{:keys [kind lo hi p scale offset minimum maximum]}]
  (case kind
    "boolean" [(h/draw! (g/boolean))]
    "weighted" [(h/draw! (g/boolean p))]
    "integer" [(h/draw! (g/long lo hi))]
    "affine" [(h/draw! (g/fmap #(+ offset (* scale %)) (g/long lo hi)))]
    "list" [(h/draw! (g/vector {:min-size minimum :max-size maximum} (g/long lo hi)))]
    "dependent" (let [a (h/draw! (g/long lo hi))
                      b (h/draw! (g/long lo hi))]
                  [a b (h/draw! (g/long (min a b) (max a b)))])))

(defn check [{:keys [seed program budget blob]}]
  (let [events (atom [])
        {:keys [even_only multiple_of fail_at fail_through suppress_filter]} program
        options (cond-> {:seed (unchecked-long seed) :test-cases budget
                         :database (Database/disabled) :verbosity :quiet
                         :report-multiple-failures? false :phases [:generate :shrink]}
                  blob (assoc :reproduce-failure blob)
                  suppress_filter (assoc :suppress-health-checks [:filter-too-much]))
        report (h/test-fn! options (fn [_]
                 (swap! events conj {:draws [] :verdict "interrupted"})
                 (let [values (draws program)
                       x (if (= "list" (:kind program)) (reduce + (first values)) (first values))
                       verdict (cond
                                 (or (and even_only (odd? x))
                                     (and multiple_of (not (zero? (rem x multiple_of))))) "reject"
                                 (and fail_at (<= fail_at x (or fail_through x))) "fail"
                                 :else "pass")]
                   (swap! events #(conj (pop %) {:draws values :verdict verdict}))
                   (case verdict
                     "reject" (h/assume! false)
                     "fail" (throw (ex-info "baseline counterexample" {}))
                     nil))))]
    {:trace @events
     :status (case (:status report)
               :passed "pass"
               :failed "fail"
               :error (cond
                        (:health-check-failed? report) "health_check"
                        (re-find #"Unsatisfiable" (:error report)) "unsatisfiable"
                        :else (throw (ex-info (:error report) {}))))}))

(defn emit [x] (println (json/write-str x)) (flush))
(emit {:runtime (clojure-version) :java (System/getProperty "java.version")
       :core (.version (Libhegel/load (.toPath (java.io.File. (System/getenv "HEGEL_LIBHEGEL_PATH")))))})
(doseq [line (line-seq (java.io.BufferedReader. *in*))]
  (emit (try (check (json/read-str line :key-fn keyword))
             (catch Exception e {:error (str e)}))))
