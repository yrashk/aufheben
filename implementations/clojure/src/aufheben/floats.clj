(ns aufheben.floats
  "Sample raw binary64 choices independently of the public width."
  (:require [aufheben.stream :as r]))

(defn bits [x] (Double/doubleToRawLongBits x))
(defn- real [n] (Double/longBitsToDouble n))
(defn- pow [e] (Math/scalb (double 1) (int e)))
(defn- bit-value [n] (bit-shift-left 1 n))
(def ^:private mask (dec (bit-value 52)))

(defn domain [width {:keys [min max exclude-min? exclude-max? nan? infinity?]}]
  (let [small (= width 32)
        [e m normal tiny largest]
        (case width
          32 [127 23 (double Float/MIN_NORMAL) (double Float/MIN_VALUE) (double Float/MAX_VALUE)]
          64 [1023 52 Double/MIN_NORMAL Double/MIN_VALUE Double/MAX_VALUE])
        bound (fn [v fallback]
                (let [a (double (or v fallback))]
                  (when (or (Double/isNaN a) (and small (not= a (double (unchecked-float a)))))
                    (throw (IllegalArgumentException. "invalid floating bound")))
                  a))
        a (bound min ##-Inf) b (bound max ##Inf)
        nan (if (nil? nan?) (and (= a ##-Inf) (= b ##Inf)) nan?)
        inf (if (nil? infinity?) (or (= a ##-Inf) (= b ##Inf)) infinity?)
        step (fn [x] (if small (double (Math/nextUp (unchecked-float x))) (Math/nextUp (double x))))
        lower (if exclude-min? (step a) a)
        upper (if exclude-max? (- (step (- b))) b)
        finite (and (not nan) (not inf))
        lo (if (and finite (= lower ##-Inf)) (- largest) lower)
        hi (if (and finite (= upper ##Inf)) largest upper)
        snm (if (and (< lo normal) (> hi (- normal))) tiny normal)]
    (when (or (pos? (Double/compare lo hi))
              (and nan (or (Double/isFinite a) (Double/isFinite b)))
              (and inf (Double/isFinite a) (Double/isFinite b))
              (and exclude-min? (= a ##Inf)) (and exclude-max? (= b ##-Inf))
              (and (not inf) (or (= lo ##Inf) (= hi ##-Inf))))
      (throw (IllegalArgumentException. "empty or inconsistent float bounds")))
    {:small small :e e :m m :normal normal :tiny tiny :largest largest
     :lo lo :hi hi :snm snm :nan nan :inf inf}))

(defn valid? [{:keys [lo hi nan inf snm]} x]
  (and (double? x)
       (if (Double/isNaN x) nan
         (and (or inf (Double/isFinite x))
              (not (pos? (Double/compare lo x))) (not (pos? (Double/compare x hi)))
              (or (zero? x) (>= (abs x) snm))))))

(defn simplest [{:keys [lo hi snm]}]
  (letfn [(positive [a b]
            (if (<= (Math/ceil a) b) (Math/ceil a)
              (loop [n (bits b)]
                (let [next (bit-and n (dec n))]
                  (if (and (pos? (bit-and n mask)) (>= next (bits a)))
                    (recur next) (real n))))))]
    (cond (pos? lo) (positive (max lo snm) hi)
          (neg? hi) (- (positive (max (- hi) snm) (- lo)))
          (zero? hi) hi :else 0.0)))

(defn project [{:keys [small lo hi largest]} x]
  (if (and small (Double/isFinite x))
    (let [n (unchecked-float x)]
      (if (Float/isFinite n) (double n)
        (let [a (max lo (- largest)) b (min hi largest)
              t (/ (double (bit-and mask (bits x))) mask)]
          (double (unchecked-float (+ a (* (- b a) t)))))))
    x))

(defn- signed [{:keys [lo hi snm]} rng sample]
  (let [sign (r/sign-bit rng)]
    (some (fn [negative]
            (let [l (max snm (if negative (- hi) lo))
                  h (min Double/MAX_VALUE (if negative (- lo) hi))]
              (when (<= l h)
                (when-let [x (sample l h)] (if negative (- x) x)))))
          [sign (not sign)])))

(defn- band [d rng start end]
  (signed d rng
    (fn [a b]
      (let [l (bits (max a start)) h (bits (min b end))]
        (when (<= l h)
          (let [base (bit-shift-left (r/uniform64 rng (bit-shift-right l 52) (bit-shift-right h 52)) 52)]
            (real (r/uniform64 rng (max base l) (min (+ base mask) h)))))))))

(defn- integral [{:keys [m] :as d} rng half]
  (signed d rng
    (fn [a b]
      (let [shift (if half 0.5 0.0)
            l (max (if half 0 1) (Math/ceil (- a shift)))
            h (min (if half (dec (bit-value m)) (bit-value (inc m))) (Math/floor (- b shift)))]
        (when (<= l h)
          (let [l (long l) h (long h) first (r/width l)
                k (+ first (r/index rng (inc (- (r/width h) first))))
                v (bit-value k)]
            (+ shift (r/uniform64 rng (max l (quot v 2)) (min h (dec v))))))))))

(defn- edge [{:keys [m largest small] :as d} rng near-one]
  (let [raw #(if small (Float/floatToRawIntBits (unchecked-float %)) (bits %))
        value #(if small (double (Float/intBitsToFloat %)) (real %))]
    (signed d rng
      (fn [a b]
        (let [l (raw a) h (raw (min b largest))]
          (if near-one
            (let [one (raw 1.0) span (bit-value (- m 1 (r/index rng m)))
                  sides [[one (dec (+ one span))] [(inc (- one (* 2 span))) (dec one)]]]
              (some (fn [[x y]]
                      (when (<= (max l x) (min h y))
                        (value (r/uniform64 rng (max l x) (min h y)))))
                    (if (r/sign-bit rng) (reverse sides) sides)))
            (let [first (max 1 (bit-shift-right (+ l (dec (bit-value m))) m))
                  last (bit-shift-right h m)]
              (when (<= first last)
                (let [v (bit-shift-left (r/uniform64 rng first last) m)]
                  (value (if (and (r/sign-bit rng) (> v l)) (dec v) v)))))))))))

(defn- ratio-sample [{:keys [lo hi] :as d} rng]
  (let [decimal (r/sign-bit rng)
        odd-denominator #(inc (* 2 (r/uniform64 rng 1 500)))
        q (if decimal (long (Math/pow 10 (inc (r/index rng 8)))) (odd-denominator))
        n (r/uniform64 rng 1 (if decimal (* 100 q) 300))
        n (if (zero? (mod n (if decimal 5 q))) (inc n) n)
        x (/ (double (if (r/sign-bit rng) (- n) n)) q)]
    (cond (valid? d x) x (valid? d (- x)) (- x)
          (Double/isFinite (- hi lo))
          (let [den (odd-denominator)]
            (+ lo (* (- hi lo) (/ (double (r/uniform64 rng 1 (dec den))) den)))))))

(defn- category [{:keys [lo hi small m e tiny normal largest nan] :as d} rng i]
  (let [pick (fn [& xs]
               (let [pool (vec (distinct (map bits (filter #(valid? d %) xs))))]
                 (when (seq pool) (real (pool (r/index rng (count pool)))))))
        successor (fn [x] (cond small (double (Math/nextUp (unchecked-float x)))
                                (= Long/MIN_VALUE (bits x)) 0.0
                                :else (Math/nextUp (double x))))]
    (case i
      0 (pick lo hi (successor lo) (+ lo 1.0) (- hi 1.0) (- (successor (- hi))))
      1 (band d rng normal (Math/nextDown 0.1))
      2 (band d rng tiny (- normal tiny))
      3 (edge d rng true)
      4 (integral d rng false)
      5 (integral d rng true)
      6 (band d rng (pow e) largest)
      (7 8) (let [k (quot (if (= i 7) (inc e) (- 1 e)) 2)]
              (band d rng (pow (- k (if (= i 7) 1 2))) (Math/nextDown (double (pow (inc k))))))
      9 (when nan
          (let [sign (if (r/sign-bit rng) Long/MIN_VALUE 0)
                payload (if (r/sign-bit rng) (bit-value 51) (r/uniform64 rng 1 mask))]
            (real (bit-or sign 0x7ff0000000000000 payload))))
      10 (pick ##Inf ##-Inf)
      11 (pick largest (- largest))
      12 (let [v (pow (inc m))] (pick v (- v)))
      13 (pick 0.0 -0.0)
      14 (edge d rng false)
      15 (ratio-sample d rng)
      nil)))

(defn sample [{:keys [lo hi snm] :as d} rng]
  (if-not rng (simplest d)
    (let [u (r/fraction rng)
          i (count (take-while #(<= % u) (reductions + (:float-weights rng))))
          x (category d rng i)]
      (if (valid? d x) x
        (or (when (r/sign-bit rng) (band d rng snm Double/MAX_VALUE))
            (let [t (r/fraction rng)
                  y (+ (* (max lo (- Double/MAX_VALUE)) (- 1.0 t)) (* (min hi Double/MAX_VALUE) t))]
              (if (valid? d y) y (simplest d))))))))
