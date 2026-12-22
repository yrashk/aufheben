(ns aufheben.properties
  (:require [hegel-clj.core :as h]
            [hegel-clj.generator :as g]
            [aufheben.tape :as tape]
            [clojure.test :refer [deftest is run-tests]]))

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

(defn check []
  (let [{:keys [fail error]} (run-tests 'aufheben.properties)]
    (assert (zero? (+ fail error)))))
