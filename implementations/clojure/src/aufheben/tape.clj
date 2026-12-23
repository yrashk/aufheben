(ns aufheben.tape
  (:require [aufheben.short-deflate :as block])
  (:import [java.util Base64]
           [java.nio ByteBuffer ByteOrder]
           [java.io ByteArrayInputStream ByteArrayOutputStream]
           [java.util.zip DeflaterOutputStream InflaterInputStream]))

(def ^:private limit (* 16 1024 1024))

(defn- little [n]
  (.array (.putInt (.order (ByteBuffer/allocate 4) ByteOrder/LITTLE_ENDIAN) (int n))))

(defn- write-records [^ByteArrayOutputStream out values]
  (.write out ^bytes (little (count values)))
  (doseq [v values]
    (cond
      (and (map? v) (:clone v))
      (do (.write out 5) (write-records out (:clone v)))
      (double? v) (do (.write out 2)
                      (.write out ^bytes (.array (.putLong (.order (ByteBuffer/allocate 8)
                                                                    ByteOrder/LITTLE_ENDIAN)
                                                          (Double/doubleToRawLongBits v)))))
      (bytes? v) (do (.write out 3) (.write out ^bytes (little (alength ^bytes v))) (.write out ^bytes v))
      (::non-scalar-text v)
      (let [^bytes words (::non-scalar-text v)]
        (.write out 4)
        (.write out ^bytes (little (quot (alength words) 4)))
        (.write out words))
      (string? v) (let [xs (.toArray (.codePoints ^String v))]
                    (.write out 4)
                    (.write out ^bytes (little (alength xs)))
                    (doseq [x xs] (.write out ^bytes (little x))))
      (boolean? v)
      (do (.write out 1) (.write out (int (if v 1 0))))
      :else (let [bs (.toByteArray (biginteger v))]
        (.write out 0)
        (.write out 10)
        (.write out ^bytes (little (alength bs)))
        (.write out (byte-array (reverse bs)))))))

(defn encode [values]
  (let [out (ByteArrayOutputStream.) packed (ByteArrayOutputStream.)]
    (write-records out values)
    (if-let [block (block/pack (.toByteArray out))]
      (.write packed ^bytes block)
      (with-open [z (DeflaterOutputStream. packed)] (.writeTo out z)))
    (let [compress (< (.size packed) (.size out))
          envelope (ByteArrayOutputStream.)]
      (.write envelope (int (if compress 1 0)))
      (.writeTo (if compress packed out) envelope)
      (.encodeToString (Base64/getEncoder) (.toByteArray envelope)))))

(defn- text-record [^ByteBuffer buf size]
  ;; A complete but unused record may contain any u32. A non-scalar
  ;; stays distinct from a string so it cannot satisfy a text draw.
  (let [start (.position buf) s (StringBuilder.)]
    (loop [i 0]
      (if (= i size) (.toString s)
        (let [x (.getInt buf)]
          (if (and (<= 0 x 0x10ffff) (not (<= 0xd800 x 0xdfff)))
            (do (.appendCodePoint s x) (recur (inc i)))
            (let [words (byte-array (* 4 size))]
              (.position buf start)
              (.get buf words)
              {::non-scalar-text words})))))))

(defn decode [^String blob]
  (when (> (count blob) (* 2 limit)) (throw (IllegalArgumentException. "oversize blob")))
  (let [in (ByteArrayInputStream. (.decode (Base64/getDecoder) blob))
        raw (case (.read in)
              0 (.readAllBytes in)
              1 (with-open [z (InflaterInputStream. in)] (.readNBytes z (inc limit)))
              (throw (IllegalArgumentException. "unknown envelope")))
        buf (.order (ByteBuffer/wrap raw) ByteOrder/LITTLE_ENDIAN)
        u8 #(bit-and 255 (.get buf))]
    (when (> (alength raw) limit) (throw (IllegalArgumentException. "oversize tape")))
    (letfn [(records [depth]
              (when (> depth 100) (throw (IllegalArgumentException. "clone depth")))
              (let [n (.getInt buf)]
                (when-not (<= 0 n (quot (.remaining buf) 2))
                  (throw (IllegalArgumentException. "bad choice count")))
                (vec
                 (repeatedly n
                   (fn []
                     (let [tag (u8) sub (when (<= tag 1) (u8))]
                       (cond
                         (or (= tag 3) (= tag 4))
                         (let [size (.getInt buf)]
                           (when-not (<= 0 size (quot (.remaining buf) (if (= tag 3) 1 4)))
                             (throw (IllegalArgumentException. "invalid sized field")))
                           (if (= tag 3)
                             (let [bs (byte-array size)] (.get buf bs) bs)
                             (text-record buf size)))
                         (= tag 2) (Double/longBitsToDouble (.getLong buf))
                         (= tag 5) {:clone (records (inc depth))}
                         (= tag 1) (not (zero? sub))
                         (and (= tag 0) (<= sub 10))
                         (let [size (if (= sub 10) (.getInt buf) (bit-shift-left 1 (mod sub 5)))]
                           (when-not (<= 0 size (.remaining buf))
                             (throw (IllegalArgumentException. "bad integer length")))
                           (let [bs (byte-array size)]
                             (.get buf bs)
                             (cond (zero? size) 0N
                                   (<= 5 sub 9) (bigint (BigInteger. 1 (byte-array (reverse bs))))
                                   :else (bigint (BigInteger. (byte-array (reverse bs)))))))
                         :else (throw (IllegalArgumentException. "unsupported choice")))))))))]
      (records 0))))
