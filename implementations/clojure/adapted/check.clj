(require '[hegel-clj.core :as h]
         '[hegel-clj.generator :as g]
         '[hegel-clj.clojure-test :as ht]
         '[clojure.test :as t])

;; These helpers exist only on the adapted path. Check the classpath as well.
(assert (re-find #"adapted/src" (str (clojure.java.io/resource "hegel_clj/core.clj"))))
(assert (ht/pass? (ht/capture-reports (t/is (= 7 7)))))
(assert (not (ht/pass? (ht/capture-reports (t/is (= 7 8))))))
(assert (= [4] (h/sample 2 (g/just 4))))
(binding [t/report (fn [_])]
  (assert (= :failed (:status (ht/with {:seed 1 :test-cases 1}
                              [x (g/long 3 3)]
                              (t/is (= 4 x)))))))
