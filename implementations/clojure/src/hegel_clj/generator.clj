(ns hegel-clj.generator
  (:refer-clojure :exclude [float double boolean long vector set filter])
  (:require [aufheben.clones :as clones]
            [aufheben.stream :as stream]
            [aufheben.floats :as fp]
            [aufheben.sized :as sized]
            [aufheben.recursion :as recursion]))

(defrecord Generator [sample])
(defn generator? [g] (instance? Generator g))
(defn composite-fn [f] (->Generator f))
(defmacro composite [& body] `(composite-fn (fn [tc#] ~@body)))

(defn- grouped [label sample]
  (assoc (->Generator
          (fn [{:keys [nodes spans] :as tc}]
            (let [start (count @nodes) slot (count @spans)]
              (vswap! spans conj nil)
              (try (sample tc)
                   (finally
                     ;; Abandoned recursive branches also participate in span copying.
                     (vswap! spans assoc slot [label [start (count @nodes)]]))))))
         :shape label))

(defn just [x] (grouped :constant (constantly x)))
(defn fmap [f g] (grouped :mapped (comp f (:sample g))))
(defn bind [f g] (->Generator (fn [tc] ((:sample (f ((:sample g) tc))) tc))))

(defn- choice [{:keys [nodes tape rng phase child-spans]} kind constraints forced valid generate repair]
  (let [i (count @nodes)
        ;; A generated prefix may change the length and types of later fields.
        ;; Actual replay requires a compatible recorded choice at each step.
        v (cond
            (nil? tape) (generate rng)
            (not= phase :generate) (get tape i)
            (>= i (count tape)) (generate rng)
            (valid (tape i)) (tape i)
            :else repair)]
    (clones/primitive! child-spans kind i (if (nil? v) i (inc i)))
    (when-not (valid v) (throw (ex-info "choice did not reproduce" {::invalid true})))
    (vswap! nodes conj {:type kind :value v :constraints constraints :was_forced forced})
    v))

(defn boolean
  ([] (boolean 0.5))
  ([p]
   (when-not (<= 0 p 1) (throw (IllegalArgumentException. "invalid probability")))
   (let [p (clojure.core/double p) forced (or (zero? p) (= p 1.0))
         raw (grouped :bool
               #(choice % "boolean" {:p p} forced
                        (fn [v] (and (boolean? v) (or (not forced) (= v (= p 1.0)))))
                        (fn [rng] (cond forced (= p 1.0) rng (stream/coin rng p) :else false))
                        (pos? p)))]
     (grouped :boolean (:sample raw)))))

(defn- integer-field [lo hi dependent?]
  (when-not (and (integer? lo) (integer? hi) (<= lo hi))
    (throw (IllegalArgumentException. "invalid integer bounds")))
  (let [center (min hi (max lo 0))
        repair (cond dependent? center (< center hi) (inc' center)
                     (> center lo) (dec' center) :else center)]
    #(choice % "integer" {:min_value lo :max_value hi :shrink_towards 0 :weights nil}
               false (fn [v] (and (integer? v) (<= lo v hi)))
               (fn [rng] (if rng (stream/draw rng lo hi) center)) repair)))

(defn- raw-integer [lo hi dependent?]
  (grouped :int (integer-field lo hi dependent?)))

(defn wide-integer [lo hi] (grouped :integer (:sample (raw-integer lo hi false))))
(defn dependent-integer [lo hi] (grouped :integer (:sample (raw-integer lo hi true))))

(defn- bounded [cast lo hi]
  (let [raw (raw-integer (cast lo) (cast hi) false)]
    (grouped :integer (comp cast (:sample raw)))))

(defn long
  ([] (long {}))
  ([{:keys [min max]}] (long (or min Long/MIN_VALUE) (or max Long/MAX_VALUE)))
  ([lo hi] (bounded clojure.core/long lo hi)))

(defn integer
  ([] (integer {}))
  ([{:keys [min max]}] (integer (or min Integer/MIN_VALUE) (or max Integer/MAX_VALUE)))
  ([lo hi] (bounded int lo hi)))

(defn tuple [& gens]
  (grouped [:tuple (mapv :shape gens)]
           (fn [tc] (mapv #((:sample %) tc) gens))))

(defn sampled-from [xs]
  (let [values (vec xs) index (:sample (raw-integer 0 (dec (count values)) false))]
    (grouped :sample #(values (index %)))))

(defn one-of [gens]
  (let [parts (vec gens) index (:sample (raw-integer 0 (dec (count parts)) false))]
    (grouped [:branch (mapv :shape parts)] (fn [tc] ((:sample (parts (index tc))) tc)))))

(defn- interrupt! []
  (throw (ex-info "generator exhausted its retries" {::invalid true})))

(defn filter [pred gen]
  (let [attempt (grouped :attempt (:sample gen))]
    (grouped :filter
      (fn [tc]
        (loop [remaining 3]
          (when (zero? remaining) (interrupt!))
          (let [x ((:sample attempt) tc)]
            (if (pred x) x (recur (dec remaining)))))))))

(defn- more? [tc lo hi p i stop?]
  (if (= lo hi) (< i hi)
    (let [required (< i lo) forced (or required stop? (= i hi))
          ;; Replay ignores one forced slot, even if absent. Recording a
          ;; node advances the cursor. Shrink prefixes retain their limit.
          source (if (and forced (= :final (:phase tc))) (assoc tc :tape nil) tc)]
      (choice source "boolean" {:p p} forced
              #(and (boolean? %) (or (not forced) (= % required)))
              #(cond forced required % (stream/continuation % p) :else false)
              (and (not stop?) (< i hi))))))

(defn vector [{:keys [size min-size max-size unique?]} gen]
  (let [lo (or min-size size 0) hi (or max-size size)]
    (when-not (and (integer? lo) (integer? hi) (<= 0 lo hi Integer/MAX_VALUE))
      (throw (IllegalArgumentException. "requires valid bounded size")))
    (let [gap (min (max lo 5) (/ (- hi lo) 2.0))
          p (- 1.0 (/ 1.0 (+ 2.0 gap)))]
      (grouped [:vector (:shape gen)]
        (fn [tc]
          (when (and (not unique?) (empty? @(:nodes tc)) (= :integer (:shape gen)))
            (vreset! (:vector-size tc) [lo hi]))
          (loop [xs [] seen #{} retries 0]
            (let [i (count xs)
                  stop? (> retries (max 3 (* 2 i)))]
              (when (and stop? (< i lo)) (interrupt!))
              (if (more? tc lo hi p i stop?)
                (let [x ((:sample gen) tc)]
                  (if (contains? seen x)
                    (recur xs seen (inc retries))
                    (recur (conj xs x) (if unique? (conj seen x) seen) retries)))
                xs))))))))

(defn set [opts gen]
  (let [items (vector (assoc opts :unique? true) gen)]
    (->Generator (comp clojure.core/set (:sample items)))))

(defn- selection [kind {:keys [size min-size max-size]} population value-gen]
  (let [items (vec population) n (count items)
        lo (or min-size size 0) hi (or max-size size n)]
    (when-not (and (integer? lo) (integer? hi) (<= 0 lo hi n))
      (throw (IllegalArgumentException. "invalid selection size")))
    (when (and (= kind :dictionary)
               (or (not (generator? value-gen)) (not= n (count (distinct items)))))
      (throw (IllegalArgumentException. "dictionary requires distinct keys and a value generator")))
    (let [p (- 1.0 (/ 1.0 (+ 2.0 (min (max lo 5) (/ (- hi lo) 2.0)))))]
      (grouped [kind (:shape value-gen)]
        (fn [tc]
          ;; Keep positions distinct until the final projection. Exhausting
          ;; the population ends the draw without a trailing stop marker.
          (loop [left (vec (range n)) picked []]
            (if (and (seq left) (more? tc lo hi p (count picked) false))
              (let [i ((:sample (raw-integer 0 (dec (count left)) false)) tc)
                    pos (left i)
                    entry (if value-gen [(items pos) ((:sample value-gen) tc)] pos)]
                (recur (into (subvec left 0 i) (subvec left (inc i))) (conj picked entry)))
              (case kind
                :dictionary (into {} picked)
                :subsequence (mapv items (sort picked))
                :permutation (mapv items picked)))))))))

(defn permutation "Draw every position once in selection order." [xs]
  (selection :permutation {:size (count xs)} xs nil))

(defn subsequence "Sample positions and restore their source order." [opts xs]
  (selection :subsequence opts xs nil))

(defn dictionary "Draw keys without replacement, drawing a value after each key."
  [opts keys value-gen]
  (selection :dictionary opts keys value-gen))

(defn- leaf-target [tc maximum]
  ((:sample
    (grouped :int
      #(choice % "integer" {:min_value 2 :max_value maximum :shrink_towards 0 :weights nil}
               false (fn [x] (and (integer? x) (<= 2 x maximum)))
               (fn [rng] (if rng (stream/leaf-target rng maximum) 2)) (min 3 maximum)))) tc))

(defn recursive
  "Generate a leaf or a branch built from a generator of smaller children."
  ([leaf branch] (recursive {} leaf branch))
  ([{:keys [max-depth max-leaves] :or {max-depth 32 max-leaves 100}} leaf branch]
   (when-not (and (integer? max-depth) (<= 0 max-depth Integer/MAX_VALUE)
                  (integer? max-leaves) (<= 0 max-leaves Long/MAX_VALUE)
                  (generator? leaf) (ifn? branch))
     (throw (IllegalArgumentException. "invalid recursive generator")))
   (grouped :recursive
     (fn [tc]
       (let [decision (fn [p forced generate]
                        ((:sample (grouped :bool
                                    ;; The node count advances the tape cursor even if
                                    ;; a forced stop ignores its slot or fills a missing one.
                                    #(choice (if forced (assoc % :tape nil) %) "boolean" {:p p} forced
                                             (fn [x] (and (boolean? x) (or (not forced) (false? x))))
                                             generate (not forced)))) tc))
             choose? (fn [p]
                       (decision p (zero? p) #(if (and % (pos? p)) (stream/coin % p) false)))
             target (if (and (>= max-leaves 2) (choose? 0.75)) (leaf-target tc max-leaves) 1)]
         (recursion/draw max-depth max-leaves target choose?
                         #((:sample leaf) tc)
                         (fn [child]
                           (let [g (branch (grouped :recursive (fn [_] (child))))]
                             ((:sample g) tc)))
                         (fn [again forced]
                           (decision 0.5 forced #(if (and % (not forced)) again false)))))))))

;; Ordered special networks from Hegel special.rs (LICENSE.hegel).
;; Pairs hold network bases and the number of host bits.
(def ^:private v4-networks
  [[0x00000000 24]
   [0x0a000000 24]
   [0x64400000 22]
   [0x7f000000 24]
   [0xa9fe0000 16]
   [0xac100000 20]
   [0xc0000000 8]
   [0xc0000000 3]
   [0xc0000008 0]
   [0xc0000009 0]
   [0xc000000a 0]
   [0xc00000aa 0]
   [0xc00000ab 0]
   [0xc0000200 8]
   [0xc01fc400 8]
   [0xc034c100 8]
   [0xc0586300 8]
   [0xc0a80000 16]
   [0xc0af3000 8]
   [0xc6120000 17]
   [0xc6336400 8]
   [0xcb007100 8]
   [0xf0000000 28]
   [0xffffffff 0]])
(def ^:private v6-networks
  [[0x00000000000000000000000000000001 0]
   [0x00000000000000000000000000000000 0]
   [0x00000000000000000000ffff00000000 32]
   [0x0064ff9b000000000000000000000000 32]
   [0x0064ff9b000100000000000000000000 80]
   [0x01000000000000000000000000000000 64]
   [0x20010000000000000000000000000000 105]
   [0x20010000000000000000000000000000 96]
   [0x20010001000000000000000000000001 0]
   [0x20010001000000000000000000000002 0]
   [0x20010002000000000000000000000000 80]
   [0x20010003000000000000000000000000 96]
   [0x20010004011200000000000000000000 80]
   [0x20010010000000000000000000000000 100]
   [0x20010020000000000000000000000000 100]
   [0x20010db8000000000000000000000000 96]
   [0x20020000000000000000000000000000 112]
   [0x2620004f800000000000000000000000 80]
   [0xfc000000000000000000000000000000 121]
   [0xfe800000000000000000000000000000 118]])

(defn- field [tc hi]
  ((integer-field 0 hi false) tc))

(defn- network-value [tc networks]
  (let [[base bits] (networks (int (field tc (dec (count networks)))))]
    (+ base (field tc (dec (stream/pow2 bits))))))

(defn- octets [width n]
  (let [x (biginteger n)]
    (byte-array (for [i (reverse (range width))]
                  (.byteValue (.shiftRight x (* 8 i)))))))

(defn- sample-v4 [tc]
  (java.net.InetAddress/getByAddress
    (if (zero? (field tc 1))
      (byte-array (repeatedly 4 #(unchecked-byte (int (field tc 255)))))
      (octets 4 (network-value tc v4-networks)))))

(defn ipv4
  "Generate an Inet4Address, optionally in a canonical IPv4 subnet."
  ([] (->Generator sample-v4))
  ([base prefix]
   (when-not (and (integer? base) (integer? prefix) (<= 0 prefix 32) (<= 0 base 4294967295))
     (throw (IllegalArgumentException. "invalid IPv4 network")))
   (let [size (stream/pow2 (- 32 prefix))]
     (when-not (zero? (mod base size))
       (throw (IllegalArgumentException. "noncanonical IPv4 network")))
     (let [draw (integer-field base (dec (+ base size)) false)]
       (->Generator #(java.net.InetAddress/getByAddress (octets 4 (draw %))))))))

(defn- words128 [tc]
  (let [size (stream/pow2 64) hi (dec size)]
    (+ (* size (field tc hi)) (field tc hi))))

(defn- sample-v6 [tc]
  ;; The generic factory collapses IPv4-mapped addresses to four bytes.
  (java.net.Inet6Address/getByAddress nil
    (octets 16 (if (zero? (field tc 1)) (words128 tc) (network-value tc v6-networks))) (int -1)))

(defn ipv6 [] (->Generator sample-v6))
(defn ip-address []
  (->Generator #(if (zero? (field % 1)) (sample-v4 %) (sample-v6 %))))

(defn uuid
  "Generate a java.util.UUID. Specify :version 1..5 or :allow-nil? true."
  ([] (uuid {}))
  ([{:keys [version allow-nil?]}]
   (when (and (some? version) (or allow-nil? (not (#{1 2 3 4 5} version))))
     (throw (IllegalArgumentException. "invalid UUID options")))
   (->Generator
     (fn [tc]
       (if (and allow-nil? (choice tc "boolean" {:p 0.1} false boolean?
                                  #(and (some? %) (stream/coin % 0.1)) true))
         (java.util.UUID. 0 0)
         (let [bits (words128 tc)
               n (biginteger (if version bits (max 1 bits)))
               hi (.longValue (.shiftRight n 64)) lo (.longValue n)]
           (if version
             (java.util.UUID. (bit-or (bit-and-not hi 0xf000) (bit-shift-left (clojure.core/long version) 12))
                              (bit-or Long/MIN_VALUE (bit-and lo 0x3fffffffffffffff)))
             (java.util.UUID. hi lo))))))))

(defn- sized-value [a b ranges]
  (when-not (and (integer? a) (integer? b) (<= 0 a b Integer/MAX_VALUE))
    (throw (IllegalArgumentException. "invalid size bounds")))
  (if (= [] ranges)
    (if (zero? a) (just "") (throw (IllegalArgumentException. "empty alphabet")))
    (let [constraints (cond-> {:min_size a :max_size b} ranges (assoc :intervals ranges))
          [valid draw default] (if ranges (sized/text a b ranges) (sized/binary a b))
          kind (if ranges "string" "bytes")]
      (grouped kind
        (fn [tc]
          (let [v (choice tc kind constraints false valid draw default)]
            (if ranges v (aclone ^bytes v))))))))

(defn binary
  "Draw a byte array of bounded length."
  [{:keys [min-size max-size] :or {min-size 0 max-size 100}}]
  (sized-value min-size max-size nil))

(defn text
  "Draw a string with size bounds in Unicode scalar values."
  [{:keys [min-size max-size alphabet] :or {min-size 0 max-size 100}}]
  (sized-value min-size max-size (if alphabet (sized/alphabet alphabet) (sized/intervals {}))))

(defn characters
  "Draw a single scalar string from a codec and optional code point bounds."
  [opts] (sized-value 1 1 (sized/intervals opts)))

(defn floating
  "Draw at the given width, keeping exceptional binary64 payloads intact."
  [width opts]
  (let [{:keys [lo hi snm nan inf] :as d} (fp/domain width opts)
        constraints {:min_value lo :max_value hi :smallest_nonzero_magnitude snm
                     :allow_nan nan :allow_infinity inf}]
    (grouped :float
      (fn [tc]
        (fp/project d (choice tc "float" constraints false
                              #(fp/valid? d %) #(fp/sample d %) (fp/simplest d)))))))

(defn double
  ([] (double {}))
  ([opts] (floating 64 opts))
  ([lo hi] (double {:min lo :max hi})))

(defn float
  ([] (float {}))
  ([opts] (let [g (floating 32 opts)]
            (grouped :float (comp unchecked-float (:sample g)))))
  ([lo hi] (float {:min lo :max hi})))
