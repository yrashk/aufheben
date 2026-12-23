(in-package #:aufheben)

(defun sample-size (rng lo hi)
  (if (= lo hi) lo
      (let* ((gap (min (max lo 5) (/ (- hi lo) 2d0)))
             (p (- 1d0 (/ 1d0 (+ 2d0 gap))))
             (u (unit rng)))
        (if (zerop u) hi (min hi (+ lo (truncate (/ (log u) (log p)))))))))

(defun sized-choice (kind constraints pool sampler valid)
  (let ((trivial (first pool)))
    (lambda ()
      (record-span kind)
      (let ((x (next-choice
                valid
                (lambda (source)
                  (if source
                      (let ((rng (source-rng source)))
                        (if (< (unit rng) (min 0.5d0 (* 0.01d0 (length pool))))
                            (pick rng pool)
                            (funcall sampler rng)))
                      (copy-seq trivial)))
                (lambda () (copy-seq trivial)))))
        ;; Keep the recorded choice isolated from mutations by the callback.
        (push (list :type kind :value (copy-seq x) :was-forced nil :constraints constraints)
              (trial-nodes *trial*))
        (copy-seq x)))))

(defun byte-strings (lo hi)
  "Generate an octet vector with inclusive length bounds."
  (check-type lo (integer 0 *))
  (check-type hi (integer 0 *))
  (assert (<= lo hi))
  (flet ((octets (n &optional (value 0))
           (make-array n :element-type '(unsigned-byte 8) :initial-element value)))
    (let ((pool (append (list (octets lo))
                        (when (and (zerop lo) (plusp hi)) (list (octets 1)))
                        (when (<= lo 1 hi) (list (octets 1 255))))))
      (sized-choice
       "bytes" (list :min-size lo :max-size hi) pool
       (lambda (rng)
         (let ((out (octets (sample-size rng lo hi))))
           (dotimes (i (length out) out)
             (setf (aref out i) (ldb (byte 8 32) (word rng))))))
       (lambda (x) (and (typep x '(vector (unsigned-byte 8))) (<= lo (length x) hi)))))))

;; Hegel GLOBAL_CONSTANTS_STRINGS in selection order (see LICENSE.hegel).
(defparameter *text-constants*
  (list
   "undefined"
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
   (map 'string #'code-char '(97 10 98 13 99 133 100 11 101 12 102 8232 103 8233 104 13 10 105))
   ))

(defun scalar-ranges (intervals)
  (let (ranges)
    (dolist (interval (sort intervals #'< :key #'car))
      (destructuring-bind (lo hi) interval
        (when (<= lo hi)
          (if (and ranges (<= lo (1+ (aref (first ranges) 1))))
              (setf (aref (first ranges) 1) (max hi (aref (first ranges) 1)))
              (push (vector lo hi) ranges)))))
    (coerce (nreverse ranges) 'vector)))

(defun scalar-count (ranges pivot)
  (loop for interval across ranges
        sum (max 0 (- (min (1+ (aref interval 1)) pivot) (aref interval 0)))))

(defun scalar-order (ranges n)
  ;; Start at '0', then reverse the lower band and continue in scalar order.
  (let ((start (scalar-count ranges 48)) (stop (min n (1+ (scalar-count ranges 90)))))
    (lambda (i)
      (let ((rank (cond ((< i (- stop start)) (+ i start))
                        ((< i stop) (- stop 1 i)) (t i))))
        (loop for interval across ranges
              for lo = (aref interval 0)
              for size = (1+ (- (aref interval 1) lo))
              when (< rank size) return (code-char (+ lo rank))
              do (decf rank size))))))

(defun scalar-position (rng n)
  (cond ((<= n 256) (uniform-index rng n))
        ((< (unit rng) 0.2d0) (+ 256 (uniform-index rng (- n 256))))
        (t (uniform-index rng 256))))

(defun string-generator (lo hi ranges)
  (check-type lo (integer 0 *))
  (check-type hi (integer 0 *))
  (assert (<= lo hi))
  (when (zerop (length ranges))
    (assert (zerop lo))
    (return-from string-generator (lambda () "")))
  (let* ((n (scalar-count ranges #x110000))
         (at (scalar-order ranges n))
         (first (funcall at 0)))
    (flet ((allowed (s)
             (and (stringp s) (<= lo (length s) hi)
                  (loop for c across s always
                    (loop for interval across ranges
                          thereis (<= (aref interval 0) (char-code c) (aref interval 1)))))))
      (let ((pool (append (list (make-string lo :initial-element first))
                          (when (and (zerop lo) (plusp hi)) (list ""))
                          (loop for k in '(1 2) when (<= lo k hi)
                                collect (make-string k :initial-element first))
                          (remove-if-not #'allowed *text-constants*))))
        (sized-choice
         "string" (list :min-size lo :max-size hi :intervals ranges) pool
         (lambda (rng)
           (let* ((subset (loop repeat (1+ (uniform-index rng (min n 10)))
                                collect (funcall at (scalar-position rng n))))
                  (out (make-string (sample-size rng lo hi))))
             (dotimes (i (length out) out)
               (setf (char out i) (pick rng subset)))))
         #'allowed)))))

(defun text (minimum maximum &key alphabet)
  "Generate Unicode scalar strings, optionally from an explicit alphabet."
  (string-generator minimum maximum
                    (if alphabet
                        (scalar-ranges (loop for c across alphabet for i = (char-code c)
                                             do (assert (not (<= #xd800 i #xdfff)))
                                             collect (list i i)))
                        #(#(0 #xd7ff) #(#xe000 #x10ffff)))))

(defun characters (&key (codec "utf-8") (min-codepoint 0) (max-codepoint #x10ffff)
                     (include-characters "") (exclude-characters ""))
  "Generate one scalar as a string using a filtered codepoint domain."
  (let* ((limit (cond ((equal codec "utf-8") #x10ffff)
                      ((equal codec "ascii") 127)
                      ((member codec '("latin-1" "iso-8859-1") :test #'equal) 255)
                      (t (error "Invalid codec"))))
         (lo min-codepoint) (hi (min max-codepoint limit))
         (intervals (list (list lo (min hi #xd7ff)) (list (max lo #xe000) hi))))
    (assert (and (integerp lo) (integerp max-codepoint) (<= 0 lo max-codepoint #x10ffff)))
    (loop for c across exclude-characters for n = (char-code c) do
      (setf intervals
            (loop for (a b) in intervals
                  if (<= a n b) append (list (list a (1- n)) (list (1+ n) b))
                  else collect (list a b))))
    (loop for c across include-characters for n = (char-code c) do
      (assert (and (<= n limit) (not (<= #xd800 n #xdfff)) (not (find c exclude-characters))))
      (push (list n n) intervals))
    (string-generator 1 1 (scalar-ranges intervals))))
