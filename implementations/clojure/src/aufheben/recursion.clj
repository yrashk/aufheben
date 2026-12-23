(ns aufheben.recursion)

;; Estimate the expected number of leaves at each depth. Interpolate
;; the transition between the high branching probability and the tail.
(defn- profile [target arity tail depth]
  (if (zero? depth) [0 tail 1.0]
    (let [grow 0.95
          level #(+ (- 1.0 grow) (* grow arity %))
          base (/ (- 1.0 tail) (- 1.0 (* tail arity)))]
      (loop [lo base hi (level base) boundary 0]
        (let [next-level (level hi)]
          (cond
            (and (< hi target) (< boundary (min depth 4096)) (>= (- next-level hi) 1e-9))
            (recur hi next-level (inc boundary))
            (<= hi target) [boundary grow hi]
            (>= lo target) [boundary tail lo]
            :else [boundary (+ tail (* (- grow tail) (/ (- target lo) (- hi lo)))) target]))))))

(defn draw
  "Keep statistics on completed branches, even across abandoned attempts.
  A branch receives a function for requesting a child of the current node."
  [depth maximum target choose? leaf branch retry?]
  (let [branches (volatile! 0) children (volatile! 0)
        arity #(/ (+ 0.5 @children) (+ 0.25 @branches))
        exhausted (Object.)]
    (loop [attempt 0 reprices 0]
      (when (= 9 attempt)
        (throw (ex-info "recursive budget exhausted" {:hegel-clj.generator/invalid true})))
      (let [effective (max 1 (bit-shift-right (long target) attempt))
            price (fn [n]
                    (let [k (max 1.0 (+ (arity) attempt))]
                      (min 0.95 (/ (double (dec n)) (- (* n k) 1.0)))))
            budget (max 2 (min effective 4294967296))
            initial (price budget)
            leaves (volatile! 0)]
        (letfn [(probability [level]
                  (cond
                    (>= level depth) 0.0
                    (= effective 1) (price budget)
                    :else (let [tail (price 2)
                                [boundary middle] (profile effective (arity) tail depth)]
                            (cond (< level boundary) 0.95 (= level boundary) middle :else tail))))
                (visit [level]
                  (if (choose? (probability level))
                    (let [counted (volatile! 0)
                          result (branch (fn []
                                           (vswap! counted inc)
                                           (visit (inc level))))]
                      (vswap! branches inc)
                      (vswap! children + @counted)
                      result)
                    (do
                      (when (> (vswap! leaves inc) maximum)
                        (throw (ex-info "leaf budget exceeded" {::limit exhausted})))
                      (leaf))))]
          (let [out (try (visit 0)
                         (catch clojure.lang.ExceptionInfo e
                           (if (identical? exhausted (::limit (ex-data e))) exhausted (throw e))))]
            (if (identical? out exhausted)
              (recur (inc attempt) reprices)
              (let [again (if (= effective 1)
                            (> (- (price budget) initial) 0.05)
                            (let [[_ _ reachable] (profile effective (arity) 0.0 depth)]
                              (and (< (* 2 @leaves) effective) (<= effective (* 2 reachable)))))]
                (if (retry? again (>= reprices 2))
                  (recur (inc attempt) (inc reprices))
                  out)))))))))
