(ns aufheben.sized
  (:require [aufheben.stream :as stream]))

;; Ordered GLOBAL_CONSTANTS_STRINGS from Hegel (see LICENSE.hegel).
(def ^:private strings
  ["undefined"
   "null"
   "NULL"
   "nil"
   "NIL"
   "true"
   "false"
   "True"
   "False"
   "TRUE"
   "FALSE"
   "None"
   "none"
   "if"
   "then"
   "else"
   "__dict__"
   "__proto__"
   "0"
   "1e100"
   "0..0"
   "0/0"
   "1/0"
   "+0.0"
   "Infinity"
   "-Infinity"
   "Inf"
   "INF"
   "NaN"
   "999999999999999999999999999999"
   ",./;'[]\\-=<>?:\"{}|_+!@#$%^&*()`~"
   "Ω≈ç√∫˜µ≤≥÷åß∂ƒ©˙∆˚¬…æœ∑´®†¥¨ˆøπ“‘¡™£¢∞§¶•ªº–≠¸˛Ç◊ı˜Â¯˘¿ÅÍÎÏ˝ÓÔÒÚÆ☃Œ„´‰ˇÁ¨ˆØ∏”’`⁄€‹›ﬁﬂ‡°·‚—±"
   "Ⱥ"
   "Ⱦ"
   "æœÆŒﬀʤʨß"
   "(╯°□°）╯︵ ┻━┻)"
   "😍"
   "🇺🇸"
   "🏻"
   "👍🏻"
   "الكل في المجمو عة"
   "᚛ᚄᚓᚐᚋᚒᚄ ᚑᚄᚂᚑᚏᚅ᚜"
   "กา"
   "ก ำกำ"
   "𝐓𝐡𝐞 𝐪𝐮𝐢𝐜𝐤 𝐛𝐫𝐨𝐰𝐧 𝐟𝐨𝐱 𝐣𝐮𝐦𝐩𝐬 𝐨𝐯𝐞𝐫 𝐭𝐡𝐞 𝐥𝐚𝐳𝐲 𝐝𝐨𝐠"
   "𝕿𝖍𝖊 𝖖𝖚𝖎𝖈𝖐 𝖇𝖗𝖔𝖜𝖓 𝖋𝖔𝖝 𝖏𝖚𝖒𝖕𝖘 𝖔𝖛𝖊𝖗 𝖙𝖍𝖊 𝖑𝖆𝖟𝖞 𝖉𝖔𝖌"
   "𝑻𝒉𝒆 𝒒𝒖𝒊𝒄𝒌 𝒃𝒓𝒐𝒘𝒏 𝒇𝒐𝒙 𝒋𝒖𝒎𝒑𝒔 𝒐𝒗𝒆𝒓 𝒕𝒉𝒆 𝒍𝒂𝒛𝒚 𝒅𝒐𝒈"
   "𝓣𝓱𝓮 𝓺𝓾𝓲𝓬𝓴 𝓫𝓻𝓸𝔀𝓷 𝓯𝓸𝔁 𝓳𝓾𝓶𝓹𝓼 𝓸𝓿𝓮𝓻 𝓽𝓱𝓮 𝓵𝓪𝔃𝔂 𝓭𝓸𝓰"
   "𝕋𝕙𝕖 𝕢𝕦𝕚𝕔𝕜 𝕓𝕣𝕠𝕨𝕟 𝕗𝕠𝕩 𝕛𝕦𝕞𝕡𝕤 𝕠𝕧𝕖𝕣 𝕥𝕙𝕖 𝕝𝕒𝕫𝕪 𝕕𝕠𝕘"
   "ʇǝɯɐ ʇᴉs ɹolop ɯnsdᴉ ɯǝɹo˥"
   "NUL"
   "COM1"
   "LPT1"
   "Scunthorpe"
   "Ṱ̺̺̕o͞ ̷i̲̬͇̪͙n̝̗͕v̟̜̘̦͟o̶̙̰̠kè͚̮̺̪̹̱̤ ̖t̝͕̳̣̻̪͞h̼͓̲̦̳̘̲e͇̣̰̦̬͎ ̢̼̻̱̘h͚͎͙̜̣̲ͅi̦̲̣̰̤v̻͍e̺̭̳̪̰-m̢iͅn̖̺̞̲̯̰d̵̼̟͙̩̼̘̳ ̞̥̱̳̭r̛̗̘e͙p͠r̼̞̻̭̗e̺̠̣͟s̘͇̳͍̝͉e͉̥̯̞̲͚̬͜ǹ̬͎͎̟̖͇̤t͍̬̤͓̼̭͘ͅi̪̱n͠g̴͉ ͏͉ͅc̬̟h͡a̫̻̯͘o̫̟̖͍̙̝͉s̗̦̲.̨̹͈̣"
   "मनीष منش"
   "पन्ह पन्ह त्र र्च कृकृ ड्ड न्हृे إلا بسم الله"
   "lorem لا بسم الله ipsum 你好1234你好"
   "a\nb\rcd\u000be\ff g h\r\ni"])

(defn- points [^String s] (.toArray (.codePoints s)))
(defn- length-of [^String s] (.codePointCount s 0 (.length s)))
(defn- scalar? [n] (and (<= 0 n 0x10ffff) (not (<= 0xd800 n 0xdfff))))

(defn- merge-ranges [ranges]
  (reduce (fn [acc [a b]]
            (let [[lo hi] (peek acc)]
              (if (and hi (<= a (inc hi)))
                (conj (pop acc) [lo (max b hi)])
                (conj acc [a b])))) [] (sort ranges)))

(defn alphabet [s]
  (let [xs (points s)]
    (when-not (every? scalar? xs) (throw (IllegalArgumentException. "surrogate in alphabet")))
    (merge-ranges (map #(vector % %) xs))))

(defn intervals [{:keys [codec minimum maximum include exclude]
                  :or {minimum 0 maximum 0x10ffff include "" exclude ""}}]
  (let [limit (case codec "ascii" 127 ("latin-1" "iso-8859-1") 255 (nil "utf-8") 0x10ffff)
        hi (min maximum limit)
        skip (set (points exclude))
        adds (points include)
        split (fn [a b]
                (loop [lo a cuts (sort (filter #(<= a % b) skip)) out []]
                  (if-let [cut (first cuts)]
                    (recur (inc cut) (next cuts) (cond-> out (< lo cut) (conj [lo (dec cut)])))
                    (cond-> out (<= lo b) (conj [lo b])))))]
    (when-not (and (<= 0 minimum maximum 0x10ffff)
                   (every? #(and (scalar? %) (<= % limit) (not (skip %))) adds))
      (throw (IllegalArgumentException. "invalid character range")))
    (merge-ranges (concat (split minimum (min hi 0xd7ff)) (split (max 0xe000 minimum) hi)
                          (map #(vector % %) adds)))))

(defn- order [ranges]
  (let [below (fn [c] (reduce + (map (fn [[a b]] (max 0 (- (min c (inc b)) a))) ranges)))
        size (below 0x110000) start (below 48) stop (min size (inc (below 90)))]
    [size (fn [i]
            (loop [ix (cond (< i (- stop start)) (+ i start)
                            (< i stop) (- stop 1 i) :else i)
                   [[a b] & tail] ranges]
              (if (<= ix (- b a)) (+ a ix) (recur (- ix (inc (- b a))) tail))))]))

(defn- choose [rng xs] (nth xs (stream/index rng (count xs))))

(defn- length! [rng a b]
  (if (= a b) a
    (let [u (stream/fraction rng)
          p (- 1.0 (/ 1.0 (+ 2.0 (min (max a 5) (/ (- b a) 2.0)))))]
      (if (zero? u) b (min b (+ a (long (/ (Math/log u) (Math/log p)))))))))

(defn- plan [a b pool valid sample]
  (when-not (and (integer? a) (integer? b) (<= 0 a b Integer/MAX_VALUE))
    (throw (IllegalArgumentException. "invalid size bounds")))
  [valid (fn [rng]
           (cond (nil? rng) (first pool)
                 (< (stream/fraction rng) (min 0.5 (* 0.01 (count pool)))) (choose rng pool)
                 :else (sample rng))) (first pool)])

(defn binary [a b]
  (let [pool (cond-> [(byte-array a)]
               (and (= a 0) (pos? b)) (conj (byte-array 1))
               (<= a 1 b) (conj (byte-array [-1])))]
    (plan a b pool #(and (bytes? %) (<= a (alength ^bytes %) b))
          (fn [rng]
            (let [bs (byte-array (length! rng a b))]
              (dotimes [i (alength bs)] (aset-byte bs i (stream/octet rng)))
              bs)))))

(defn text [a b ranges]
  (let [[n at] (order ranges)
        valid (fn [s] (and (string? s) (<= a (length-of s) b)
                            (every? (fn [x] (some (fn [[lo hi]] (<= lo x hi)) ranges))
                                    (points s))))
        copies (fn [k] (.repeat (Character/toString (int (at 0))) k))
        pool (into (cond-> [(copies a)]
                     (and (= a 0) (pos? b)) (conj "")
                     (<= a 1 b) (conj (copies 1))
                     (<= a 2 b) (conj (copies 2))) (filter valid strings))]
    (plan a b pool valid
          (fn [rng]
            (let [pick #(at (if (<= n 256) (stream/index rng n)
                              (if (< (stream/fraction rng) 0.2)
                                (+ 256 (stream/index rng (- n 256))) (stream/index rng 256))))
                  subset (vec (repeatedly (inc (stream/index rng (min 10 n))) pick))
                  s (StringBuilder.)]
              (dotimes [_ (length! rng a b)] (.appendCodePoint s (int (choose rng subset))))
              (.toString s))))))
