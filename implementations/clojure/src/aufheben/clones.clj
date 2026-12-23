(ns aufheben.clones
  "Nested test cases own their entropy and tape, but share the callback lifetime."
  (:require [aufheben.shrink :as shrink]
            [aufheben.stream :as stream]))

(defn child! [{:keys [nodes phase rng tape open depth] :as parent}]
  (when-not @open (throw (IllegalStateException. "inactive test case")))
  (let [slot (count @nodes)
        record (get tape slot)
        depth (inc (or depth 0))]
    (when (or (> depth 100)
              (and (or (some? record) (not= phase :generate)) (not (and (map? record) (contains? record :clone)))))
      (throw (ex-info "expected clone" {:hegel-clj.generator/invalid true})))
    (let [child (assoc parent :nodes (volatile! []) :spans (volatile! [])
                       :depth depth :child-spans (volatile! [])
                       :rng (stream/child rng) :tape (:clone record))]
      ;; Keep the creation slot even if siblings take turns making draws.
      (vswap! nodes conj {:child child})
      child)))

(defn snapshot [nodes]
  (mapv (fn [{:keys [child] :as node}]
          (if child
            {:type "clone" :was_forced false
             :value (snapshot @(:nodes child))
             :constraints {:spans @(:child-spans child)}}
            node)) nodes))

(defn values [nodes]
  (mapv (fn [{:keys [type value]}]
          (if (= "clone" type) {:clone (values value)} value)) nodes))

;; Labels for the pinned frontend's direct draw and primitive generator.
(def labels
  {"integer" ["12151622342271564127" "4292566895643532246"]
   "boolean" ["11831254163728645249" "14264759746430117512"]})

(defn primitive! [spans kind start end]
  (when spans
    (doseq [label (labels kind)]
      (vswap! spans conj [label start end false]))))

(defn- chain [depth fields]
  (nth (iterate (fn [xs] [{:clone xs}]) fields) depth))

(defn- schedule [best passes]
  (loop [pending passes]
    (let [groups (group-by (fn [step]
                             (let [before @best]
                               (step)
                               (not= before @best))) pending)]
      (when (seq (groups true))
        (recur (concat (groups true) (groups false)))))))

(defn- leaf [nodes depth probe]
  (let [best (volatile! (values nodes))
        outcomes (volatile! {@best true})
        {:keys [min_value max_value]} (:constraints (first nodes))]
    (letfn [(attempt [xs eligible]
              (if (contains? @outcomes xs) (@outcomes xs)
                (let [fails (probe xs depth eligible)]
                  (vswap! outcomes assoc xs fails)
                  fails)))
            (remove-level [level]
              (when (pos? level)
                (dotimes [_ 9] (probe [] level false))))
            (scalar []
              (vreset! best [(shrink/integer min_value max_value (first @best)
                               #(attempt [%1] %2) #(remove-level depth))]))
            (visit [level]
              (if (= depth level)
                (if (= 1 (count nodes)) (scalar)
                  (vreset! best (shrink/child-pair nodes @best
                                  (fn [xs eligible mode]
                                    (cond (= mode :continuation)
                                          (let [result (probe xs depth eligible)]
                                            (vswap! outcomes assoc xs result) result)
                                          (= 2 (count xs)) (attempt xs eligible)
                                          :else (probe xs depth false))))))
                (schedule best [#(remove-level level)
                                #(probe [] (inc level) false)
                                (fn []
                                  (loop []
                                    (let [before @best]
                                      (visit (inc level))
                                      (when (not= before @best) (recur)))))])))]
      (visit 0)
      (chain depth @best))))

(defn- siblings [nodes evaluate]
  (let [leaves (mapv (comp first :value) nodes)
        initial (mapv :value leaves)
        best (volatile! initial)
        seen (volatile! {initial true})
        records (fn [pair] (mapv #(hash-map :clone (if (nil? %) [] [%])) pair))
        limits (mapv (fn [{:keys [constraints]}]
                       [(:min_value constraints) (:max_value constraints)]) leaves)
        centers (mapv (fn [[a b]] (min b (max 0 a))) limits)]
    (letfn [(structural [repair]
              (let [[a b] @best [lo hi] (limits 0)
                    x (centers 0)
                    donor (cond (or (not repair) (<= lo b hi)) b
                                (= b (centers 1)) x
                                (< x hi) (inc' x)
                                (> x lo) (dec' x)
                                :else x)]
                (when-not (some #(= donor (first %)) (keys @seen))
                  (dotimes [_ 2] (evaluate (records [b]) false)))
                (when (= a b) (evaluate (records [nil nil]) false))
                (doseq [pair [[nil nil] [nil b] [a nil]]] (evaluate (records pair) false))))
            (descend []
              (doseq [i [0 1]]
                (let [[lo hi] (limits i)
                      probe (fn [x eligible]
                              (let [pair (assoc @best i x)]
                                (when-not (contains? @seen pair)
                                  (vswap! seen assoc pair (evaluate (records pair) eligible)))
                                (@seen pair)))
                      delete (fn [] (dotimes [_ 9] (evaluate (records (assoc @best i nil)) false)))]
                  (vswap! best assoc i (shrink/integer lo hi (@best i) probe delete)))))]
      (structural true)
      (loop []
        (let [before @best]
          (descend)
          (when (not= before @best) (recur))))
      (when (not= initial @best) (descend) (structural false))
      (records @best))))

(defn reduce-tree [initial evaluate]
  (loop [nodes initial depth 0]
    (cond
      (and (zero? depth) (= 2 (count nodes))
           (every? #(and (= "clone" (:type %)) (= 1 (count (:value %)))
                         (= "integer" (get-in % [:value 0 :type]))) nodes))
      (siblings nodes evaluate)
      (and (= 1 (count nodes)) (= "clone" (:type (first nodes))))
      (recur (:value (first nodes)) (inc depth))
      (and (pos? depth) (<= 1 (count nodes) 2) (every? #(= "integer" (:type %)) nodes))
      (leaf nodes depth (fn [xs level eligible] (evaluate (chain level xs) eligible)))
      :else (values initial))))
