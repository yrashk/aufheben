(ns aufheben.check
  (:require [clojure.data.json :as json]
            [aufheben.properties :as properties]
            [clojure.java.io :as io]
            [clojure.walk :refer [postwalk]]
            [hegel-clj.core :as h]
            [hegel-clj.generator :as g]))

(defn- decode [x]
  (if (and (vector? x) (= "integer" (first x))) (bigint (second x)) x))

(defn- encode [x]
  (if (and (integer? x) (>= (abs (bigint x)) 9223372036854775808N))
    ["integer" (str x)] x))

(defn- generator [{:keys [kind p lo hi scale offset parts minimum maximum]}]
  (case kind
    "list" (g/vector {:min-size minimum :max-size maximum} (g/wide-integer lo hi))
    "boolean" (g/boolean)
    "weighted" (g/boolean p)
    ("integer" "dependent") (if (<= Long/MIN_VALUE lo hi Long/MAX_VALUE)
                (g/long lo hi) (g/wide-integer lo hi))
    "affine" (g/fmap #(+' offset (*' % scale)) (g/wide-integer lo hi))
    "tuple" (let [gs (mapv generator parts)]
              (g/composite-fn (fn [tc] (mapv #((:sample %) tc) gs))))))

(defn run [request]
  (let [{:keys [op seed budget program blob]} (postwalk decode request)
        replay (= "replay" op)
        {:keys [even_only multiple_of fail_at fail_through suppress_filter]} program
        events (volatile! [])
        gen (generator program)
        opts (cond-> {:seed (or seed 0) :test-cases (or budget 32)
                      :observe #(vswap! events conj %)}
               replay (assoc :reproduce-failure blob)
               suppress_filter (assoc :suppress-health-checks [:filter-too-much]))
        report (h/test! opts
                 (if (= "dependent" (:kind program))
                   (h/let [a gen b gen c (g/wide-integer (min a b) (max a b))]
                     (assert (<= (min a b) c (max a b))))
                   (h/let [v gen x (if (= "list" (:kind program)) (reduce +' 0 v) v)]
                     (when even_only (h/assume! (even? x)))
                     (when multiple_of (h/assume! (zero? (rem x multiple_of))))
                     (when (if fail_at (<= fail_at x (or fail_through x)) replay)
                       (throw (ex-info "counterexample" {}))))))
        failure (first (:failures report))
        result (case (:status report)
                 :passed {:status "pass"}
                 :failed {:status "fail" :draws (:draws (peek @events)) :blob (:reproduce-blob failure)}
                 :error (cond (:health-check-failed? report)
                              {:status "health_check" :check "filter_too_much"}
                              (= "Unsatisfiable" (:error report)) {:status "unsatisfiable"}
                              :else (throw (ex-info (:error report) {}))))]
    (when-not (contains? #{nil "run" "replay"} op) (throw (ex-info "unsupported op" {})))
    (postwalk encode
      (if replay {:event (peek @events) :blob (:blob result)} {:trace @events :result result}))))

(defn- verify [path]
  (let [totals (volatile! {:runs 0 :callbacks 0 :replays 0 :skipped 0})]
    (doseq [file (file-seq (io/file path)) :when (.endsWith (.getName file) ".json")
            :let [doc (json/read-str (slurp file) :key-fn keyword)]
            {:keys [program seed budget trace result]} (:runs doc)]
      (if (or (#{"integer" "dependent" "affine" "weighted" "boolean"} (:kind program))
              (and (= "list" (:kind program)) (= (:minimum program) (:maximum program))
                   (or (nil? (:fail_at program))
                       (and (= 2 (:minimum program)) (= 0 (:lo program))))))
        (let [out (run {:program program :seed seed :budget (or budget (get-in doc [:settings :test_cases]))})]
          (when-not (= out {:trace trace :result result})
            (let [pair (first (remove #(apply = %) (map vector trace (:trace out))))]
              (throw (ex-info (str file " " program " " seed " " pair " " result " " (:result out)) {}))))
          (vswap! totals update :runs inc)
          (vswap! totals update :callbacks + (count trace))
          (when (= "fail" (:status result))
            (assert (= {:event (peek trace) :blob (:blob result)}
                       (run {:op "replay" :program program :blob (:blob result)})))
            (vswap! totals update :replays inc)))
        (vswap! totals update :skipped inc)))
    (assert (pos? (:runs @totals)))
    (println @totals)))

(defn -main [& [path]]
  (if path (do (properties/check) (verify path))
    (doseq [line (line-seq (java.io.BufferedReader. *in*))]
      (println (try (json/write-str (run (json/read-str line :key-fn keyword)))
                    (catch Exception e (json/write-str {:error (str e)}))))
      (flush))))
