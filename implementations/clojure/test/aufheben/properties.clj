(ns aufheben.properties
  (:require [hegel-clj.core :as h]
            [hegel-clj.generator :as g]
            [aufheben.tape :as tape]
            [aufheben.short-deflate :as block]
            [clojure.test :refer [deftest is run-tests]]))

(deftest code-length-limit
  ;; A 31-item reduction of seed 713414 needs a seven-bit header rebalance.
  (let [prices [-63 -1811 6103 428 28664 -128 -2603 -2218 32766 417 -6769 2983 -8
                12456 27038 -2876 -371 6469 2019 -407 -29 -20379
                -24741 335 -981 -32768 20419 -571 17403 8989 -3263]
        saved (str "AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQBydVBTUH/"
                   "7g+/MN78OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhTW4MrOhamLf4F"
                   "Pg5YbtESjJeU7whfLprq2mXC9bvExGzG8Y7HM96aBcLiIkw=")]
    (is (= saved (tape/encode prices)))
    (is (= prices (tape/decode saved)))))

(deftest distant-readings
  ;; The same 12 readings recur at distances 4,896 and 7,296 in 8 KiB.
  (doseq [[gap saved] [[600 "AXic7djJDYMAEAPAJeKVqlNFLu5OAeESEOIxfnjkFty0VfV8bFXt4Tv7E7/xF/+xi30c4hinOMclvkiSJEmSJMkb6x8jSZIkeYVN7TmTFXtpLLw="]
                       [900 "AXic7dm5EYMAEAPAw0Pkql2FP/5OgUEhIRmrQDuqQU1bVc/HVtUevrM/8Rt/8R+72MchjnGKc1ziiyRJkiRJkiRJkuRt9D+S5za150pWZPUsvA=="]]]
    (let [motif (range 150 162)
          xs (vec (concat [1024] motif (repeat gap 128) motif (repeat (- 988 gap) 128) (repeat 12 0)))]
      (is (= saved (tape/encode xs)))
      (is (= xs (tape/decode saved))))))

(deftest short-blocks
  ;; A 1,024-byte body repeats ASCII A..K after 1,000 bytes.
  (let [prefix (biginteger 91020243411355680035258945N)
        x (+' prefix (.shiftLeft prefix 8000) (.shiftLeft java.math.BigInteger/ONE 8104))]
    (is (= "AXic7dM5EQAwCATAY9LFVf7Pv5XU0GKBufWwApN/Akptfcy1z30gopjcc1ED/gcK" (tape/encode [x]))))
  ;; A 4,096-byte body repeats ASCII A..K after 4,050 bytes.
  (let [prefix (biginteger 91020243411355680035258945N)
        x (+' prefix (.shiftLeft prefix 32400) (.shiftLeft java.math.BigInteger/ONE 32680))]
    (is (= "AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW" (tape/encode [x]))))
  (is (= "AXicpcQxAQAACALB19FWNiM6dOCGG+I+LRVhFlkAzw=="
         (tape/encode [(+ 2N (.shiftLeft java.math.BigInteger/ONE 511))])))
  (let [encode #(.encodeToString (java.util.Base64/getEncoder) (block/pack %))
        distant (concat (.getBytes "!ABCDEFGHIJK" "US-ASCII") (repeat 277 0)
                        (.getBytes "ABCDEFGHIJK" "US-ASCII"))]
    (is (= "eJztwIEAAAAAgKD9qVcY4GCVASwAAQ==" (encode (byte-array 300))))
    (is (= "eJzt0EcRADAIALBaqRT28u+HL3dYIBLyAYlFzSPrnW38NK2BBiY=" (encode (byte-array distant)))))
  (doseq [n (concat (range 1 119) [147 148 193 257 258 259 300])]
    (let [v (.shiftLeft java.math.BigInteger/ONE (* 8 (dec n)))]
      (is (= [v] (tape/decode (tape/encode [v])))))))

(deftest scalar-laws
  (let [counted (atom 0)
        report (h/test! {:seed 112813721 :test-cases 128}
                 (h/let [x (g/integer) y (g/long) lo (min x y) hi (max x y)
                         n (g/long lo hi)
                         flag (g/boolean)
                         mapped (g/fmap inc (g/integer 0 8))
                         z (g/bind #(g/long 0 %) (g/integer 0 9))]
                   (assert (and (instance? Integer x) (instance? Long y) (<= lo n hi)))
                   (assert (and (<= 1 mapped 9) (<= 0 z 9)))
                   (assert (= [flag x y] (tape/decode (tape/encode [flag x y]))))
                   (swap! counted inc)))]
    (is (:passed? report))
    (is (= 128 @counted))))

(deftest threshold-and-replay
  (doseq [seed (range 16)]
    (let [body (fn [_] (h/let [x (g/integer 0 255)] (h/assume! (even? x)) (assert (< x 17))))
          r (h/test-fn! {:seed seed :test-cases 64} body)
          failure (first (:failures r))
          events (atom [])
          again (h/test-fn! {:reproduce-failure (:reproduce-blob failure)
                             :observe #(swap! events conj %)} body)]
      (is (= {"x" 18} (:draws failure)))
      (is (= :failed (:status again)))
      (is (= ["final"] (mapv :phase @events)))
      (is (= [18] (:draws (first @events)))))))

(deftest probe-order
  (let [tr (atom [])
        result (h/test! {:seed 2416530330386448247 :test-cases 31
                         :observe #(when (= "shrink" (:phase %))
                                     (swap! tr conj (first (:draws %))))}
                 (assert (< (h/draw! (g/integer 0 256)) 256)))]
    (is (= :failed (:status result)))
    (is (= [0 1 128 85 51 36 25 254 255 2 4 8 16 32 64 192 224 240 248 252 253 251] @tr))))

(deftest settings-controls
  (let [events (atom [])
        report (h/test! {:seed 2 :test-cases 1 :reproduce-failure "AAEAAAAACgEAAAAK"}
                 (h/let [x (g/long -100 100)]
                   (swap! events conj [x (h/final?)])
                   (assert (< x 10))))]
    (is (= :failed (:status report)))
    (is (= [[10 true]] @events)))
  (is (:passed? (h/test! {:suppress-health-checks [:filter-too-much] :test-cases 1}
                  (h/draw! (g/boolean)))))
  (let [calls (atom [])
        r (h/test! {:seed 17816704553623318382N :test-cases 1
                    :reproduce-failure "AAEAAAAACgUAAAAAAACAAA=="}
            (h/let [x (g/long 2147483647 2147483649)]
              (swap! calls conj x)
              (assert (not= 2147483648 x))))]
    (is (= :failed (:status r)))
    (is (= [2147483648] @calls)))
  (doseq [[checks n] [[[] 50] [[:filter-too-much] 459]]]
    (let [calls (atom 0)
          report (h/test! {:seed 0 :suppress-health-checks checks}
                   (swap! calls inc) (h/draw! (g/boolean)) (h/assume! false))]
      (is (= n @calls))
      (is (= (= n 50) (:health-check-failed? report)))
      (is (= :error (:status report))))))

(deftest negative-controls
  (doseq [xs [[] [true] [11] [2]]]
    (is (= "Did not reproduce"
           (:error (h/test! {:reproduce-failure (tape/encode xs)}
                     (assert (< (h/draw! (g/long 0 10)) 5)))))))
  (is (thrown? Exception (tape/decode "AAAA")))
  (is (thrown? IllegalArgumentException (g/boolean -1)))
  (is (thrown? IllegalArgumentException (g/long 4 3)))
  (let [saved (atom nil)]
    (h/test-fn! {:test-cases 1} #(reset! saved %))
    (is (thrown? IllegalStateException (h/draw! @saved "closed" (g/boolean))))))

(deftest fixed-vectors
  (let [xs (h/sample {:seed 13 :test-cases 18}
                     (g/vector {:size 4} (g/integer 0 2)))]
    (is (= 18 (count xs)))
    (is (= [[1 0 0 1] [1 0 1 1] [1 1 0 1] [1 0 0 0] [0 0 1 2]]
           (subvec xs 9 14))))
  (doseq [seed (range 1 17)]
    (let [events (atom [])
          gen (g/vector {:min-size 2 :max-size 2} (g/long 0 9))
          body (fn [_] (h/let [xs gen] (assert (< (reduce + xs) 12))))
          report (h/test-fn! {:seed seed :test-cases 128 :observe #(swap! events conj %)} body)
          failure (first (:failures report))
          blob (:reproduce-blob failure)]
      (is (= {"xs" [3 9]} (:draws failure)))
      (is (= [3 9] (tape/decode blob)))
      (is (= :failed (:status (h/test-fn! {:reproduce-failure blob} body))))
      (when (= seed 1)
        (is (= [10 11] (keep-indexed #(when (= "interrupted" (:verdict %2)) %1) @events)))
        (is (= [[[3 9]]] (map :draws (filter :accepted @events)))))))
  (is (thrown? IllegalArgumentException (g/vector {:size -1} (g/boolean))))
  (is (thrown? IllegalArgumentException (g/vector {:min-size 2 :max-size 1} (g/boolean)))))

(deftest dependent-prefix
  (let [events (atom [])
        body (fn [_]
               (h/let [a (g/long 0 1) b (g/long 0 1)
                       c (g/long (min a b) (max a b))]
                 (assert (<= (min a b) c (max a b)))))
        result (h/test-fn! {:seed 15755400384264957320N :test-cases 11
                            :observe #(swap! events conj (:draws %))} body)]
    (is (:passed? result))
    (is (= [[1 0 0] [1 1 1]] (subvec @events 9)))
    (is (= :error (:status (h/test-fn! {:reproduce-failure (tape/encode [0 0 1])}
                                       (fn [tc] (body tc) (assert false))))))))

(deftest signed-endpoints
  (doseq [x [Byte/MIN_VALUE Byte/MAX_VALUE Short/MIN_VALUE Short/MAX_VALUE
             Integer/MIN_VALUE Integer/MAX_VALUE Long/MIN_VALUE Long/MAX_VALUE]]
    (let [neighbor (if (neg? x) (inc x) (dec x))
          gen (g/long (min x neighbor) (max x neighbor))
          property (fn [options target]
                     (h/test! options
                       (h/let [value gen matches (= target value)]
                         (when matches (throw (ex-info "endpoint" {}))))))
          report (property {:test-cases 32 :seed 42} x)
          failure (first (:failures report))
          replay {:reproduce-failure (:reproduce-blob failure)}]
      (is (= :failed (:status report)))
      (is (= {"value" x} (:draws failure)))
      (is (= [x] (tape/decode (:reproduce-blob failure))))
      (is (= :failed (:status (property replay x))))
      (is (= "Did not reproduce" (:error (property replay neighbor)))))))

(deftest collection-mutations
  (let [pair (g/tuple (g/boolean) (g/boolean))
        values (h/sample {:seed 7681369316327190686 :test-cases 31}
                         (g/vector {:min-size 0 :max-size 2} pair))]
    (is (= [[true false] [true false]] (nth values 12))))
  (let [alias (g/one-of [(g/just 0) (g/integer 0 0) (g/sampled-from [0])])
        values (h/sample {:seed 878018371029002110 :test-cases 31}
                         (g/vector {:max-size 2} alias))]
    (is (= [0 0] (nth values 22))))
  (let [dependent (g/bind (fn [n] (g/vector {:size n} (g/boolean))) (g/wide-integer 0 1))]
    (is (= [[]] (h/sample {:seed 15362738631831492740N :test-cases 1} dependent))))
  (is (= [[true]] (h/sample {:test-cases 1} (g/vector {:size 1N} (g/just true))))))

(deftest retries-and-continuations
  (let [events (atom [])
        report (h/test! {:seed 42 :test-cases 1 :observe #(swap! events conj %)}
                 (h/draw! (g/filter odd? (g/integer 0 0))))]
    (is (:health-check-failed? report))
    (is (= 50 (count @events)))
    (is (every? #(and (= "interrupted" (:verdict %)) (= 3 (count (:choice_nodes %)))) @events)))
  (let [lo 9007199254740992N
        xs (h/sample {:test-cases 64 :seed 106} (g/set {:size 2} (g/wide-integer lo (inc lo))))]
    (is (= 64 (count xs)))
    (is (every? #(= #{lo (inc lo)} %) xs)))
  (let [g (g/vector {:min-size 1 :max-size 2} (g/long 0 5))
        run (fn [values]
              (h/test! {:reproduce-failure (tape/encode values)}
                (h/let [xs g] (assert (< (reduce + xs) 7)))))]
    (doseq [last-slot [false true]]
      (is (= {"xs" [3 4]} (get-in (run [true 3 true 4 last-slot]) [:failures 0 :draws]))))
    (doseq [bad [[false] [true 3] [true 3 0]]]
      (is (= :error (:status (run bad)))))))

(defn check []
  (let [{:keys [fail error]} (run-tests 'aufheben.properties)]
    (assert (zero? (+ fail error)))))

(deftest positional-collections
  (let [pop [:b :a :b :c] opts {:seed 131 :test-cases 80}
        perms (h/sample opts (g/permutation pop))
        subs (h/sample opts (g/subsequence {:size 2} pop))]
    (is (= 80 (count perms) (count subs)))
    (is (every? #(= (frequencies pop) (frequencies %)) perms))
    (is (every? #{[:b :a] [:b :b] [:b :c] [:a :b] [:a :c]} subs))
    (is (some #{[:b :b]} subs))
    (is (= [[]] (h/sample opts (g/permutation []))))
    (is (thrown? IllegalArgumentException (g/subsequence {:size 5} pop)))
    (is (thrown? IllegalArgumentException (g/dictionary {} [:a :a] (g/boolean))))))

(deftest position-replay
  (let [run (fn [g values]
              (h/test! {:reproduce-failure (tape/encode values)}
                (h/let [xs g] (assert false))))
        pick (g/subsequence {:size 2} [:b :a :b])
        m (g/dictionary {:min-size 1 :max-size 2} ["a/b" "b"] (g/boolean))
        full [true 1 false true 0 true]
        report (run m full)]
    (is (= {"xs" [:b :a]} (get-in (run pick [1 0]) [:failures 0 :draws])))
    (is (= :error (:status (run pick [1 2]))))
    (is (= {"xs" {"b" false "a/b" true}} (get-in report [:failures 0 :draws])))
    (is (= full (tape/decode (get-in report [:failures 0 :reproduce-blob]))))
    (is (= {"xs" {"b" true}} (get-in (run m [true 1 true false]) [:failures 0 :draws])))
    (doseq [bad [[false] [true 1 true] [true 1 false true 1 true]]]
      (is (= :error (:status (run m bad)))))))

(deftest vector-deletion-history
  (let [events (atom [])
        report (h/test! {:seed 12128749746589158075N :test-cases 1
                         :observe #(swap! events conj %)}
                 (h/let [xs (g/vector {:min-size 2 :max-size 10} (g/long 0 1))]
                   (assert (zero? (reduce + xs)))))]
    (is (= {"xs" [0 1]} (get-in report [:failures 0 :draws])))
    (is (= (@events 18) (@events 19)))
    (is (= "interrupted" (:verdict (@events 19))))
    (is (= [true 1 true] (mapv :value (:choice_nodes (@events 19)))))
    (is (= "pass" (:verdict (@events 20))))))

(deftest variable-sum-and-replay
  (doseq [seed (range 12)]
    (let [g (g/vector {:min-size (mod seed 3) :max-size 5} (g/integer 0 6))
          check (fn [opts limit]
                  (h/test! opts (h/let [xs g] (assert (< (reduce + xs) limit)))))
          failure (first (:failures (check {:seed seed :test-cases 128} 13)))
          replay {:reproduce-failure (:reproduce-blob failure)}]
      (is (= {"xs" [1 6 6]} (:draws failure)))
      (is (= (:draws failure) (get-in (check replay 13) [:failures 0 :draws])))
      (is (= :error (:status (check replay 14)))))))

(deftest forced-vector-replay
  (let [g (g/vector {:min-size 1 :max-size 2} (g/integer 0 1))
        replay (fn [xs]
                 (h/test! {:reproduce-failure (tape/encode xs)}
                   (h/let [ys g] (assert (< (reduce + ys) 1)))))
        short [true 1 false]
        full [true 1 true 1 false]]
    (doseq [slot [true false 2 1.5 "x" (byte-array [1]) {:clone [3]}]
            [input expected] [[[slot 1 false] short]
                              [[slot 1 true 1] full]
                              [[slot 1 true 1 slot] full]]]
      (is (= (tape/encode expected) (get-in (replay input) [:failures 0 :reproduce-blob]))))
    (doseq [bad [[true 1] [true 1 1] [false] [false true false] [false 2 false]]]
      (is (= :error (:status (replay bad)))))))

(deftest vector-bisection-acceptance
  ;; The wrong half of the interval produced a passing [0] here.
  (let [events (atom [])
        report (h/test! {:seed 11886071438284198520N :test-cases 3
                         :observe #(swap! events conj %)}
                 (h/let [xs (g/vector {:max-size 2} (g/integer 0 4))]
                   (assert (< (reduce + xs) 6))))]
    (is (= {"xs" [2 4]} (get-in report [:failures 0 :draws])))
    (is (= [[2 4]] (:draws (@events 28))))
    (is (true? (:accepted (@events 28))))))

(deftest repeated-required-markers
  (doseq [threshold [1 2]]
    (let [events (atom [])
          r (h/test! {:seed 1451875 :test-cases 1 :observe #(swap! events conj %)}
              (h/let [xs (g/vector {:min-size 3 :max-size 4} (g/long 0 2))]
                (assert (< (reduce + xs) threshold))))]
      (is (= {"xs" [0 0 threshold]} (get-in r [:failures 0 :draws])))
      (doseq [e (subvec @events 36 39)]
        (is (= "interrupted" (:verdict e)))
        (is (false? (:accepted e)))
        (is (= [true 0 true 2 true] (mapv :value (:choice_nodes e))))))))

(deftest priority-after-deletion
  (let [events (atom [])
        r (h/test! {:seed 1451900 :test-cases 3 :observe #(swap! events conj %)}
            (h/let [xs (g/vector {:min-size 3 :max-size 5} (g/long 0 3))]
              (assert (< (reduce + xs) 9))))]
    (is (= {"xs" [3 3 3]} (get-in r [:failures 0 :draws])))
    (is (= 198 (count @events)))
    (is (true? (:accepted (@events 130))))
    (is (= [[3 0 3] [3 1 3] [3 3 0] [3 3 1] [3 3 2] [1 1 1]]
           (mapv (comp first :draws) (subvec @events 131 137))))))

(deftest recursive-budget-and-replay
  (let [pair #(g/tuple % %)
        leaf (g/long 0 3)
        one (g/recursive {:max-depth 10 :max-leaves 1} leaf pair)
        events (atom [])
        report (h/test! {:seed 3 :test-cases 16 :observe #(swap! events conj %)}
                 (assert (integer? (h/draw! one))))]
    (is (= :passed (:status report)))
    ;; The first attempt drew 3, then exhausted the budget at the right leaf.
    (is (= [true false 3 false false 0 false]
           (mapv :value (:choice_nodes (@events 5)))))
    (is (= [0] (:draws (@events 5))))
    (let [tree (g/recursive {:max-depth 5 :max-leaves 8} leaf pair)
          body (fn [_] (h/let [t tree] (assert (integer? t))))
          r (h/test-fn! {:seed 0 :test-cases 1} body)
          failure (first (:failures r))
          tape (:reproduce-blob failure)
          again (h/test-fn! {:reproduce-failure tape} body)
          fixed (h/test! {:reproduce-failure tape} (assert (vector? (h/draw! tree))))]
      (is (= {"t" [[[[0 2] 1] 3] [3 [[2 0] 1]]]} (:draws failure)))
      (is (= :failed (:status again)))
      (is (= (:draws failure) (get-in again [:failures 0 :draws])))
      (is (= tape (get-in again [:failures 0 :reproduce-blob])))
      (is (= :error (:status fixed)))
      (is (= "Did not reproduce" (:error fixed))))
    (is (thrown? IllegalArgumentException (g/recursive {:max-depth -1} leaf pair)))
    (is (thrown? IllegalArgumentException (g/recursive {:max-leaves -1} leaf pair)))))

(deftest forced-tree-decisions
  (let [tree (g/recursive {:max-depth 0 :max-leaves 1} (g/long 1 3) #(g/tuple % %))
        prefix [false 1 true false 2 true false 3]
        replay (fn [xs] (h/test! {:reproduce-failure (tape/encode xs)}
                          (h/let [t tree] (assert (not= 3 t)))))]
    (doseq [suffix [[] [true] [false] [2]]
            first-slot [false true 1]]
      (let [result (replay (into (assoc prefix 0 first-slot) suffix))]
        (is (= :failed (:status result)))
        (is (= (tape/encode (conj prefix false))
               (get-in result [:failures 0 :reproduce-blob])))))
    (is (= :error (:status (replay [false 1]))))))

(deftest counted-sum-unit
  (doseq [seed [38 275]]
    (let [events (atom [])
          report (h/test! {:seed seed :test-cases 1 :shrink? true :observe #(swap! events conj %)}
                   (assert (zero? (reduce +' 0 (h/draw-counted! 10 false)))))]
      (is (= [1 1] (tape/decode (get-in report [:failures 0 :reproduce-blob]))))
      (is (= (if (= seed 38) [[1 1]] [[1 7] [1 1]])
             (mapv :draws (filter :accepted @events)))))))

(deftest counted-sum-empty
  (let [report (h/test! {:seed 275 :test-cases 1 :shrink? true}
                 (assert (neg? (reduce +' 0 (h/draw-counted! 10 false)))))]
    (is (= [0] (tape/decode (get-in report [:failures 0 :reproduce-blob]))))))

(deftest counted-sum-generation
  (let [events (atom [])
        run (fn [shared?]
              (h/test! {:seed 275 :test-cases 1 :shrink? false :observe #(swap! events conj %)}
                (assert (< (reduce +' 0 (h/draw-counted! 10 shared?)) 13))))
        failed (run false)]
    (is (= [3 7 3 3] (tape/decode (get-in failed [:failures 0 :reproduce-blob]))))
    (is (= ["generate" "unreported" "unreported" "unreported" "unreported" "final"]
           (mapv :phase @events)))
    (is (= :passed (:status (run true))))))

(deftest counted-sum-replay
  (let [saved (tape/encode [2 3 4 8])
        seen (atom [])
        check (fn [limit]
                (h/test! {:reproduce-failure saved :observe #(swap! seen conj %)}
                  (let [total (reduce +' 0 (h/draw-counted! 8 true))]
                    (assert (< total limit)))))
        failure (check 7)]
    (is (= :failed (:status failure)))
    (is (= [2 3 4] (tape/decode (get-in failure [:failures 0 :reproduce-blob]))))
    (is (= :error (:status (check 8))))
    (is (= "pass" (:verdict (last @seen))))))

(deftest counted-reduction-and-replay
  (let [events (atom [])
        run (fn [opts threshold]
              (h/test! opts
                (let [xs (h/draw-counted! 10 true)]
                  (assert (< (count xs) threshold)))))
        report (run {:seed 55 :test-cases 12 :observe #(swap! events conj %)} 3)
        blob (get-in report [:failures 0 :reproduce-blob])]
    (is (= [3 0 0 0] (tape/decode blob)))
    (is (= 387 (count @events)))
    (is (= [[3 1 0 1] [3 0 0 0]] (mapv :draws (filter :accepted @events))))
    (is (= [2 0] (:draws (@events 20))))
    (is (= "interrupted" (:verdict (@events 20))))
    (is (= [10 5] (mapv #(get-in % [:constraints :max_value]) (:choice_nodes (@events 20)))))
    (is (= :failed (:status (run {:reproduce-failure blob} 3))))
    (is (= :error (:status (run {:reproduce-failure blob} 4))))
    (doseq [bad [[3 0 0] [3 4 0 0] [3 0 true 0] [11]]]
      (is (= :error (:status (run {:reproduce-failure (tape/encode bad)} 3)))))))

(deftest counted-continuation-limit
  (let [events (atom [])
        result (h/test! {:seed 7 :test-cases 12 :observe #(swap! events conj %)}
                 (h/draw-counted! 33 true)
                 (assert false))]
    (is (= [0] (tape/decode (get-in result [:failures 0 :reproduce-blob]))))
    (is (= 33 (count @events)))
    (is (= "interrupted" (:verdict (@events 7))))
    (is (= [33 0 1 1 1 0 1 0 0 0 1 1 1 1 0 1 0] (:draws (@events 7))))
    (is (= 17 (count (:choice_nodes (@events 7)))))))

(deftest counted-size-invariant
  (let [report (h/test! {:seed 945 :test-cases 80}
                 (let [xs (h/draw-counted! 17 true)]
                   (assert (<= (count xs) 17))
                   (assert (<= (reduce + xs) 17))))]
    (is (:passed? report))))

(deftest network-values
  (let [result (h/test! {:seed 1452043 :test-cases 128}
                 (h/let [ip (g/ipv4 0xc0000200 24)
                         ip6 (g/ipv6)
                         v (g/integer 1 5)
                         id (g/uuid {:version v})]
                   (assert (.startsWith (.getHostAddress ip) "192.0.2."))
                   (assert (= 16 (alength (.getAddress ip6))))
                   (assert (= v (.version id)))
                   (assert (= 2 (.variant id)))))]
    (is (:passed? result)))
  (is (thrown? IllegalArgumentException (g/ipv4 1 16)))
  (is (thrown? IllegalArgumentException (g/uuid {:version 4 :allow-nil? true}))))

(deftest uuid-replay
  (let [blob (tape/encode [3 16])
        run (fn [version]
              (h/test! {:reproduce-failure blob}
                (h/let [id (g/uuid {:version version})]
                  (assert (not= "00000000-0000-1003-8000-000000000010" (str id))))))]
    (is (= blob (get-in (run 1) [:failures 0 :reproduce-blob])))
    (is (= :error (:status (run 2))))))

(deftest bounded-values
  (let [result (h/test! {:seed 1452051 :test-cases 80}
                 (h/let [bs (g/binary {:min-size 1 :max-size 260})
                         s (g/text {:min-size 3 :max-size 5 :alphabet "🙂🙂"})
                         c (g/characters {:minimum 0xd7ff :maximum 0xe000 :include "A"})]
                   (assert (<= 1 (alength bs) 260))
                   (assert (<= 3 (.codePointCount s 0 (.length s)) 5))
                   (assert (#{"A" "\ud7ff" "\ue000"} c))))]
    (is (:passed? result)))
  (is (thrown? IllegalArgumentException (g/text {:min-size 1 :alphabet ""})))
  (is (thrown? IllegalArgumentException (g/characters {:codec "ascii" :include "🙂"}))))

(deftest sized-reproduction
  (let [raw [(byte-array [0 -1]) "🙂\u0000a"]
        encoded (tape/encode raw)
        run (fn [want] (h/test! {:reproduce-failure encoded}
                         (h/let [b (g/binary {:max-size 2})
                                 s (g/text {:alphabet "🙂a\u0000"})]
                           (assert (not= [(vec b) s] want)))))]
    (is (= encoded (get-in (run [[0 -1] "🙂\u0000a"]) [:failures 0 :reproduce-blob])))
    (is (= :error (:status (run [[0 1] "🙂\u0000a"]))))))

(deftest floating-widths
  (is (thrown? IllegalArgumentException (g/float 0.1 0.5)))
  (is (thrown? IllegalArgumentException (g/double 0.0 -0.0)))
  (is (:passed? (h/test! {:seed 94 :test-cases 64}
                  (h/let [x (g/float -1 1) y (g/double)]
                    (assert (and (instance? Float x) (<= -1 x 1) (instance? Double y)))))))
  (doseq [bits [Long/MIN_VALUE 0 0x7ff0000000000001 0x7ff8000000000002]]
    (let [x (Double/longBitsToDouble bits)]
      (is (= bits (Double/doubleToRawLongBits (first (tape/decode (tape/encode [x]))))))))
  (let [blob "AAEAAAACNQXqTEdiT84="
        replay (fn [expected]
                 (h/test! {:reproduce-failure blob}
                   (h/let [x (g/float)]
                     (assert (not= expected (Double/doubleToRawLongBits (double x)))))))]
    (is (= blob (get-in (replay 0x47ed891d20000000) [:failures 0 :reproduce-blob])))
    (is (= :error (:status (replay 0))))))

(deftest independent-streams
  (let [escaped (atom nil)
        events (atom [])
        blob (tape/encode [{:clone [23]} {:clone [true {:clone [-8]}]}])
        attempt (fn [threshold]
                  (h/test! {:reproduce-failure blob :observe #(swap! events conj %)}
                    (let [left (h/clone!) right (h/clone!)
                          flag (h/draw! right nil (g/boolean))
                          deep (h/clone! right)
                          a (h/draw! deep nil (g/integer -10 0))
                          b (h/draw! left nil (g/integer 0 30))]
                      (reset! escaped deep)
                      (assert (or (not flag) (< (+ a b) threshold))))))]
    (is (= blob (get-in (attempt 15) [:failures 0 :reproduce-blob])))
    (is (= [true -8 23] (:draws (first @events))))
    (is (= :error (:status (attempt 16))))
    (is (thrown? IllegalStateException (h/clone! @escaped)))
    (is (thrown? IllegalStateException (h/draw! @escaped nil (g/boolean))))))

(deftest nested-pair-shrink
  (let [events (atom [])
        run (fn [opts threshold]
              (h/test! opts
                (let [child (h/clone! (h/clone!))
                      first (h/draw! child nil (g/integer 0 0))
                      second (h/draw! child nil (g/integer 0 127))]
                  (assert (not (<= threshold (+ first second) 107))))))
        failure (run {:seed 14670109992689814405N :test-cases 8 :observe #(swap! events conj %)} 56)
        blob (get-in failure [:failures 0 :reproduce-blob])]
    (is (= [0 57] (:draws (get @events 51))))
    (is (= [{:clone [{:clone [0 56]}]}] (tape/decode blob)))
    (is (= :failed (:status (run {:reproduce-failure blob} 56))))
    (is (= :error (:status (run {:reproduce-failure blob} 57))))))

(deftest unused-text-words
  ;; Each tape has a legacy zero and one u32 outside the scalar domain.
  (doseq [blob ["AAIAAAAAAAAEAQAAAADYAAA=" "AAIAAAAAAAAEAQAAAAAAEQA=" "AAIAAAAAAAAEAQAAAP////8="]]
    (let [opts {:reproduce-failure blob}
          result (h/test! opts
                   (h/draw! (g/long 0 0))
                   (assert false))]
      (is (= (tape/encode [0]) (get-in result [:failures 0 :reproduce-blob])))
      (is (= :error (:status (h/test! opts
                              (h/draw! (g/long 0 0))
                              (h/draw! (g/text {:min-size 1 :max-size 1}))
                              (assert false)))))))
  (is (thrown? IllegalArgumentException (tape/decode "AAIAAAAAAAAEAQAAAP///w=="))))
