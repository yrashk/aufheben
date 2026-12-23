(require '[hegel-clj.core :as h] '[hegel-clj.generator :as g])

(def result
  (h/test! {:seed 7 :test-cases 64}
    (h/let [size (g/long 1 8)
            ;; The preceding binding supplies the inclusive upper bound after dec.
            i (g/long 0 (dec size))]
      (assert (= :item (get (vec (repeat size :item)) i))))))
(prn (:status result) (-> result :failures first :draws))
