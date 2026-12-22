(ns hegel-clj.clojure-test
  (:require [clojure.test :as t]
            [hegel-clj.core :as h]))

(defmacro with [opts bindings & body]
  `(let [report# t/report
         result# (h/test! ~opts
                   (let [failed?# (volatile! false)]
                     (binding [t/report (fn [e#]
                                          (when (h/final?) (report# e#))
                                          (when (#{:fail :error} (:type e#))
                                            (vreset! failed?# true)))]
                       (h/let ~bindings ~@body))
                     (when @failed?# (throw (ex-info "failed assertion" {::reported true})))))]
     (when-let [error# (-> result# :failures first :exception)]
       (when-not (::reported (ex-data error#)) (throw error#)))
     (when (= :error (:status result#)) (throw (ex-info (:error result#) {})))
     result#))
