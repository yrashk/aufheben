(ns aufheben.tape
  (:import [java.util Base64]
           [java.nio ByteBuffer ByteOrder]
           [java.io ByteArrayInputStream ByteArrayOutputStream]
           [java.util.zip DeflaterOutputStream InflaterInputStream]))

(def ^:private limit (* 16 1024 1024))

(defn- little [n]
  (.array (.putInt (.order (ByteBuffer/allocate 4) ByteOrder/LITTLE_ENDIAN) (int n))))

(defn encode [values]
  (let [out (ByteArrayOutputStream.) packed (ByteArrayOutputStream.)]
    (.write out ^bytes (little (count values)))
    (doseq [v values]
      (if (boolean? v)
        (do (.write out 1) (.write out (int (if v 1 0))))
        (let [bs (.toByteArray (biginteger v))]
          (.write out 0)
          (.write out 10)
          (.write out ^bytes (little (alength bs)))
          (.write out (byte-array (reverse bs))))))
    (with-open [z (DeflaterOutputStream. packed)] (.writeTo out z))
    (let [compress (< (.size packed) (.size out))
          envelope (ByteArrayOutputStream.)]
      (.write envelope (int (if compress 1 0)))
      (.writeTo (if compress packed out) envelope)
      (.encodeToString (Base64/getEncoder) (.toByteArray envelope)))))

(defn decode [^String blob]
  (when (> (count blob) (* 2 limit)) (throw (IllegalArgumentException. "oversize blob")))
  (let [in (ByteArrayInputStream. (.decode (Base64/getDecoder) blob))
        raw (case (.read in)
              0 (.readAllBytes in)
              1 (with-open [z (InflaterInputStream. in)] (.readNBytes z (inc limit)))
              (throw (IllegalArgumentException. "unknown envelope")))
        buf (.order (ByteBuffer/wrap raw) ByteOrder/LITTLE_ENDIAN)
        n (.getInt buf)
        u8 #(bit-and 255 (.get buf))]
    (when-not (and (<= (alength raw) limit) (<= 0 n (quot (.remaining buf) 2)))
      (throw (IllegalArgumentException. "bad choice count")))
    (vec
     (repeatedly n
       (fn []
         (let [tag (u8) sub (u8)]
           (cond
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
             :else (throw (IllegalArgumentException. "unsupported choice")))))))))
