(ns aufheben.check
  (:require [clojure.data.json :as json]
            [aufheben.properties :as properties]
            [aufheben.clones :as clones]
            [aufheben.tape :as tape]
            [clojure.java.io :as io]
            [clojure.walk :refer [postwalk]]
            [hegel-clj.core :as h]
            [hegel-clj.generator :as g]))

(defn- decode [x]
  (if (and (vector? x) (= "integer" (first x))) (bigint (second x)) x))

(defn- encode [x]
  (cond
    (and (double? x) (or (not (Double/isFinite x))
                         (= Long/MIN_VALUE (Double/doubleToRawLongBits x))))
    ["float" (encode (bigint (Long/toUnsignedString (Double/doubleToRawLongBits x))))]
    (bytes? x) ["bytes" (.encodeToString (java.util.Base64/getEncoder) x)]
    (and (integer? x) (>= (abs (bigint x)) 9223372036854775808N)) ["integer" (str x)]
    :else x))

(defn- generator [{:keys [kind p lo hi lo_open hi_open width scale offset parts minimum maximum element value values divisor depth leaves base prefix mixed version allow_nil alphabet codec min_codepoint max_codepoint include_characters exclude_characters]}]
  (case kind
    "float" (g/floating width {:min lo :max hi :exclude-min? lo_open :exclude-max? hi_open})
    "binary" (g/binary {:min-size minimum :max-size maximum})
    "text" (g/text {:min-size minimum :max-size maximum :alphabet alphabet})
    "characters" (g/characters {:minimum min_codepoint :maximum max_codepoint :codec codec
                                :include include_characters :exclude exclude_characters})
    "ipv4" (if base (g/ipv4 base prefix) (g/ipv4))
    "ipv6" (if mixed (g/ip-address) (g/ipv6))
    "uuid" (g/uuid {:version (when (pos? version) version) :allow-nil? allow_nil})
    ("streams" "counted" "counted-sum") nil
    "tree" (g/recursive {:max-depth depth :max-leaves leaves} (g/wide-integer lo hi)
                        (fn [child] (g/tuple child child)))
    "permutation" (g/permutation values)
    "subsequence" (g/subsequence {:min-size minimum :max-size maximum} values)
    "dict" (g/dictionary {:min-size minimum :max-size maximum} values (g/boolean))
    "list" (g/vector {:min-size minimum :max-size maximum} (g/wide-integer lo hi))
    "unique" (g/vector {:min-size minimum :max-size maximum :unique? true} (g/wide-integer lo hi))
    "set" (g/set {:min-size minimum :max-size maximum} (g/wide-integer lo hi))
    "filter" (g/filter #(not (zero? (rem % divisor))) (g/wide-integer lo hi))
    "flatmap" (g/bind (fn [n] (g/fmap #(vector n %) (g/vector {:size n} (g/boolean))))
                      (g/wide-integer lo hi))
    "boolean" (g/boolean)
    "weighted" (g/boolean p)
    ("integer" "dependent") (if (<= Long/MIN_VALUE lo hi Long/MAX_VALUE)
                (g/long lo hi) (g/wide-integer lo hi))
    "affine" (g/fmap #(+' offset (*' % scale)) (g/wide-integer lo hi))
    "constant" (g/just value)
    "sample" (g/sampled-from values)
    "sequence" (g/vector {:min-size minimum :max-size maximum} (generator element))
    "branch" (g/one-of (mapv generator parts))
    "tuple" (apply g/tuple (map generator parts))))

(defn- supported? [{:keys [kind parts minimum maximum fail_at lo hi element shrink]}]
  (case kind
    "counted-sum" (and (= 0 lo) (integer? hi)
                       (or (and (false? shrink) (integer? fail_at) (<= 1 hi 10))
                           (and (true? shrink) (= 0 fail_at) (<= 0 hi 65))
                           (and (true? shrink) (= 1 fail_at) (<= 1 hi 10))))
    "counted" (and (= 0 lo) (or (nil? fail_at) (= 0 fail_at) (<= hi 10)))
    ("tuple" "branch") (every? supported? parts)
    "sequence" (supported? element)
    "list" (or (nil? fail_at) (and (or (< minimum maximum) (= 2 minimum maximum)) (= 0 lo)))
    ("streams" "float" "binary" "text" "characters" "ipv4" "ipv6" "uuid" "tree" "permutation" "subsequence" "dict" "integer" "dependent" "affine" "weighted" "boolean" "constant" "sample" "set" "unique" "filter" "flatmap") true
    false))

(defn- portable [v]
  (cond
    (double? v) ["f64" (format "%016x" (Double/doubleToRawLongBits v))]
    (vector? v) (mapv portable v)
    (set? v) ["set" (vec (sort v))]
    (instance? java.net.Inet4Address v) (.getHostAddress v)
    (instance? java.net.Inet6Address v) (format "%032x" (java.math.BigInteger. 1 (.getAddress v)))
    (instance? java.util.UUID v) (.replace (str v) "-" "")
    :else v))

(defn- stream-sum [{:keys [steps lo hi]}]
  (loop [owners [h/*test-case*] total 0 todo steps]
    (if-let [[op index a b] (first todo)]
      (let [owner (owners index)]
        (case op
          "clone" (recur (conj owners (h/clone! owner)) total (next todo))
          "boolean" (recur owners (if (h/draw! owner nil (g/boolean)) (inc' total) total) (next todo))
          "int" (recur owners (+' total (h/draw! owner nil (g/wide-integer (or a lo) (or b hi)))) (next todo))))
      total)))

(defn run [request]
  (let [{:keys [op seed budget program blob]} (postwalk decode request)
        replay (= "replay" op)
        {:keys [even_only multiple_of fail_at fail_through suppress_filter]} program
        _ (when (and replay (#{"list" "counted" "counted-sum" "integer" "affine"} (:kind program)) (nil? fail_at))
            (throw (ex-info "missing replay threshold" {})))
        _ (when (and (= "counted-sum" (:kind program)) (not= 0 (:lo program)))
            (throw (ex-info "expected count starting at zero" {})))
        _ (when (and (not replay) (= "counted-sum" (:kind program))
                     (not (if (:shrink program)
                            (and (<= 1 budget 33) (or (> budget 1) (<= (:hi program) 10))
                                 (<= 0 (or fail_through 0)))
                            (<= 1 budget 24))))
            (throw (ex-info "unsupported total or budget" {})))
        unit? (and (not replay) (= "counted-sum" (:kind program)) (:shrink program) (= fail_at 1))
        _ (when (and unit? (not (and (= 1 (or multiple_of 1)) (pos? (or fail_through 1)))))
            (throw (ex-info "unit total must fail" {})))
        events (volatile! [])
        gen (if (or replay (supported? program)) (generator program)
              (throw (ex-info "unsupported program" {:kind (:kind program)})))
        opts (cond-> {:seed (or seed 0) :test-cases (or budget 32)
                      :observe (fn [event]
                                (vswap! events conj
                                  (update event :draws
                                    #(mapv portable %))))}
               (#{"streams" "counted-sum"} (:kind program)) (assoc :shrink? (boolean (:shrink program)))
               replay (assoc :reproduce-failure blob)
               suppress_filter (assoc :suppress-health-checks [:filter-too-much]))
        report (h/test! opts
                 ;; The adapted test! macro gives its callback the local name case.
                 (clojure.core/case (:kind program)
                   "streams"
                   (let [x (stream-sum program)]
                     (when (and fail_at (<= fail_at x (or fail_through x)))
                       (throw (ex-info "counterexample" {}))))
                   ("counted" "counted-sum")
                   (let [xs (h/draw-counted! (:hi program) (:sized program))
                         n (if (= "counted-sum" (:kind program)) (reduce +' 0 xs) (count xs))]
                     (when even_only (h/assume! (even? n)))
                     (when multiple_of (h/assume! (zero? (rem n multiple_of))))
                     (when (and fail_at (<= fail_at n (or fail_through n)))
                       (throw (ex-info "counterexample" {}))))
                   "dependent"
                   (h/let [a gen b gen c (g/dependent-integer (min a b) (max a b))]
                     (assert (<= (min a b) c (max a b))))
                   (h/let [v gen x (if (= "list" (:kind program)) (reduce +' 0 v) v)]
                     (when even_only (h/assume! (even? x)))
                     (when multiple_of (h/assume! (zero? (rem x multiple_of))))
                     (when (if fail_at (<= fail_at x (or fail_through x)) replay)
                       (throw (ex-info "counterexample" {}))))))
        _ (when (and unit?
                     (not (some #(and (= "generate" (:phase %)) (= "fail" (:verdict %))
                                      (pos? (second (:draws %)))) @events)))
            (throw (ex-info "expected a positive first reading" {})))
        failure (first (:failures report))
        result (case (:status report)
                 :passed {:status "pass"}
                 :failed {:status "fail" :draws (:draws (peek @events)) :blob (:reproduce-blob failure)}
                 :error (cond (and replay (= "pass" (:verdict (peek @events))))
                              {:blob (tape/encode (clones/values (:choice_nodes (peek @events))))}
                              (:health-check-failed? report)
                              {:status "health_check" :check "filter_too_much"}
                              (= "Unsatisfiable" (:error report)) {:status "unsatisfiable"}
                              :else (throw (ex-info (:error report) {}))))]
    (when-not (contains? #{nil "run" "replay"} op) (throw (ex-info "unsupported op" {})))
    (postwalk encode
      (if replay {:event (peek @events) :blob (:blob result)} {:trace @events :result result}))))

(defn- verify [path]
  ;; A changed predicate still consumes the nested tape on a passing replay.
  (let [p {:kind "streams" :steps [["clone" 0] ["clone" 1] ["int" 2] ["int" 2 0 1]]
           :lo 0 :hi 0 :shrink true :fail_at 0}
        out (run {:program p :seed 0 :budget 1})
        saved (get-in out [:result :blob])]
    (assert (= {:event (assoc (peek (:trace out)) :verdict "pass") :blob saved}
               (run {:op "replay" :program (assoc p :fail_at 1) :blob saved}))))
  (let [totals (volatile! {:runs 0 :callbacks 0 :replays 0 :skipped 0})]
    (doseq [file (file-seq (io/file path)) :when (.endsWith (.getName file) ".json")
            :let [doc (json/read-str (slurp file) :key-fn keyword)]
            {:keys [program seed budget trace result]} (:runs doc)]
      (if (supported? program)
        (let [out (run {:program program :seed seed :budget (or budget (get-in doc [:settings :test_cases]))})]
          ;; Fixture parsing keywordizes all object keys. Keep actual
          ;; dictionary keys as strings on the wire, including slashes.
          (when-not (= (if (= "dict" (:kind program))
                         (update out :trace
                           #(mapv (fn [e] (update-in e [:draws 0] update-keys keyword)) %))
                         out)
                       {:trace trace :result result})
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
