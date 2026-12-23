-- Scalar order, size distribution and edge pool follow Hegel (LICENSE.hegel).
module Hegel.Sized (binary, text, characters) where

import Control.Exception (throwIO)
import Control.Monad (replicateM)
import Control.Monad.IO.Class (liftIO)
import Data.Bits
import Data.ByteString qualified as B
import Data.Char (chr, ord)
import Data.List (sort)
import Data.Text (Text)
import Data.Text qualified as T
import Hegel.Internal
import Hegel.Stream qualified as S
import Hegel.Tape

type Ranges = [(Int,Int)]

invalid :: Gen a
invalid = Gen $ liftIO $ throwIO (Invalid "invalid sized domain")

size :: Int -> Int -> S.Random Int
size lo hi
  | lo == hi = pure lo
  | otherwise = do
      u <- S.unit
      pure $ if u==0 then hi else min hi (lo+truncate (log u/log p))
  where p = 1-1/(2+min (fromIntegral (max lo 5)) (fromIntegral (hi-lo)/2))

sample :: [a] -> S.Random a -> S.Random a
sample pool draw = do
  x <- S.unit
  if x < min 0.5 (fromIntegral (length pool)*0.01) then S.pick pool else draw

-- | One opaque byte string choice. Bounds are inclusive.
binary :: Int -> Int -> Gen B.ByteString
binary lo hi
  | lo < 0 || lo > hi || hi > 1024 = invalid
  | otherwise = grouped "binary" $ do
      v <- choose basic basic (S.runDraw (Bytes <$> sample pool draw)) valid
      case v of Bytes b -> pure b; _ -> invalid
  where
    basic = Bytes (B.replicate lo 0)
    pool = [B.replicate lo 0] ++ [B.singleton 0 | lo==0 && hi>0] ++ [B.singleton 255 | lo<=1 && hi>=1]
    draw = do
      n <- size lo hi
      B.pack <$> replicateM n ((fromIntegral . flip shiftR 32) <$> S.word)
    valid (Bytes b) | lo <= B.length b && B.length b <= hi = Just (BytesNode lo hi b)
    valid _ = Nothing

merge :: Ranges -> Ranges
merge = reverse . foldl' (flip join) [] . sort
  where
    join (a,b) rest | b<a = rest
    join (a,b) ((c,d):xs) | d+1>=a = (c,max b d):xs
    join pair rest = pair:rest

-- | Generate Unicode scalar text, optionally constrained by an explicit alphabet.
text :: Maybe Text -> Int -> Int -> Gen Text
text alphabet = sized $ case alphabet of
  Nothing -> [(0,0xd7ff),(0xe000,0x10ffff)]
  Just chars -> merge [(ord c,ord c) | c <- T.unpack chars]

-- | Inclusive scalar bounds, codec ceiling, additional and excluded characters.
characters :: Int -> Int -> Int -> Text -> Text -> Gen Char
characters lo hi limit include exclude
  | lo < 0 || hi > 0x10ffff || lo > hi || limit < 0 || limit > 0x10ffff = invalid
  | any (\x -> x > limit || x `elem` removed) added = invalid
  | otherwise = T.head <$> sized ranges 1 1
  where
    added = map ord (T.unpack include)
    removed = sort (map ord (T.unpack exclude))
    split l u _ | l>u = []
    split l u [] = [(l,u)]
    split l u (c:cs)
      | c < l || c > u = split l u cs
      | otherwise = [(l,c-1) | l<c] ++ split (c+1) u cs
    ranges = merge $ split lo (minimum [hi,limit,0xd7ff]) removed ++
                     split (max 0xe000 lo) (min hi limit) removed ++ [(x,x) | x <- added]

sized :: Ranges -> Int -> Int -> Gen Text
sized ranges lo hi
  | lo < 0 || lo > hi || hi > 1024 = invalid
  | null ranges = if lo==0 then pure T.empty else invalid
  | otherwise = grouped "text" $ do
      v <- choose basic basic (S.runDraw (StringValue <$> sample pool generate)) valid
      case v of StringValue t -> pure t; _ -> invalid
  where
    allowed t = lo <= T.length t && T.length t <= hi &&
                T.all (\c -> any (\(a,b) -> a<=ord c && ord c<=b) ranges) t
    valid (StringValue t) | allowed t = Just (StringNode lo hi ranges t)
    valid _ = Nothing
    basic = StringValue minimal
    minimal = T.replicate lo first
    first = T.singleton (at 0)
    pool = [minimal] ++ [T.empty | lo==0 && hi>0] ++
           [T.replicate n first | n <- [1,2], lo<=n && n<=hi] ++ filter allowed constants
    count = sum [b+1-a | (a,b) <- ranges]
    below pivot = sum [max 0 (min pivot (b+1)-a) | (a,b) <- ranges]
    start = below 48
    end = min count (below 90+1)
    at i = locate pos ranges
      where pos | i < end-start = i+start
                | i < end = end-1-i
                | otherwise = i
    locate i ((a,b):rest)
      | i <= b-a = chr (a+i)
      | otherwise = locate (i-(b+1-a)) rest
    locate _ [] = error "scalar index out of bounds"
    position
      | count <= 256 = S.index count
      | otherwise = do
          r <- S.unit
          if r < 0.2 then (256+) <$> S.index (count-256) else S.index 256
    generate = do
      k <- S.index (min 10 count)
      subset <- replicateM (1+k) (at <$> position)
      n <- size lo hi
      T.pack <$> replicateM n (S.pick subset)

-- GLOBAL_CONSTANTS_STRINGS. Repeated pool entries affect the distribution.
constants :: [Text]
constants = [ "undefined",
              "null",
              "NULL",
              "nil",
              "NIL",
              "true",
              "false",
              "True",
              "False",
              "TRUE",
              "FALSE",
              "None",
              "none",
              "if",
              "then",
              "else",
              "__dict__",
              "__proto__",
              "0",
              "1e100",
              "0..0",
              "0/0",
              "1/0",
              "+0.0",
              "Infinity",
              "-Infinity",
              "Inf",
              "INF",
              "NaN",
              "999999999999999999999999999999",
              ",./;'[]\\-=<>?:\"{}|_+!@#$%^&*()`~",
              "Ω≈ç√∫˜µ≤≥÷åß∂ƒ©˙∆˚¬…æœ∑´®†¥¨ˆøπ“‘¡™£¢∞§¶•ªº–≠¸˛Ç◊ı˜Â¯˘¿ÅÍÎÏ˝ÓÔÒÚÆ☃Œ„´‰ˇÁ¨ˆØ∏”’`⁄€‹›ﬁﬂ‡°·‚—±",
              "Ⱥ",
              "Ⱦ",
              "æœÆŒﬀʤʨß",
              "(╯°□°）╯︵ ┻━┻)",
              "😍",
              "🇺🇸",
              "🏻",
              "👍🏻",
              "الكل في المجمو عة",
              "᚛ᚄᚓᚐᚋᚒᚄ ᚑᚄᚂᚑᚏᚅ᚜",
              "กา",
              "ก ำกำ",
              "𝐓𝐡𝐞 𝐪𝐮𝐢𝐜𝐤 𝐛𝐫𝐨𝐰𝐧 𝐟𝐨𝐱 𝐣𝐮𝐦𝐩𝐬 𝐨𝐯𝐞𝐫 𝐭𝐡𝐞 𝐥𝐚𝐳𝐲 𝐝𝐨𝐠",
              "𝕿𝖍𝖊 𝖖𝖚𝖎𝖈𝖐 𝖇𝖗𝖔𝖜𝖓 𝖋𝖔𝖝 𝖏𝖚𝖒𝖕𝖘 𝖔𝖛𝖊𝖗 𝖙𝖍𝖊 𝖑𝖆𝖟𝖞 𝖉𝖔𝖌",
              "𝑻𝒉𝒆 𝒒𝒖𝒊𝒄𝒌 𝒃𝒓𝒐𝒘𝒏 𝒇𝒐𝒙 𝒋𝒖𝒎𝒑𝒔 𝒐𝒗𝒆𝒓 𝒕𝒉𝒆 𝒍𝒂𝒛𝒚 𝒅𝒐𝒈",
              "𝓣𝓱𝓮 𝓺𝓾𝓲𝓬𝓴 𝓫𝓻𝓸𝔀𝓷 𝓯𝓸𝔁 𝓳𝓾𝓶𝓹𝓼 𝓸𝓿𝓮𝓻 𝓽𝓱𝓮 𝓵𝓪𝔃𝔂 𝓭𝓸𝓰",
              "𝕋𝕙𝕖 𝕢𝕦𝕚𝕔𝕜 𝕓𝕣𝕠𝕨𝕟 𝕗𝕠𝕩 𝕛𝕦𝕞𝕡𝕤 𝕠𝕧𝕖𝕣 𝕥𝕙𝕖 𝕝𝕒𝕫𝕪 𝕕𝕠𝕘",
              "ʇǝɯɐ ʇᴉs ɹolop ɯnsdᴉ ɯǝɹo˥",
              "NUL",
              "COM1",
              "LPT1",
              "Scunthorpe",
              "Ṱ̺̺̕o͞ ̷i̲̬͇̪͙n̝̗͕v̟̜̘̦͟o̶̙̰̠kè͚̮̺̪̹̱̤ ̖t̝͕̳̣̻̪͞h̼͓̲̦̳̘̲e͇̣̰̦̬͎ ̢̼̻̱̘h͚͎͙̜̣̲ͅi̦̲̣̰̤v̻͍e̺̭̳̪̰-m̢iͅn̖̺̞̲̯̰d̵̼̟͙̩̼̘̳ ̞̥̱̳̭r̛̗̘e͙p͠r̼̞̻̭̗e̺̠̣͟s̘͇̳͍̝͉e͉̥̯̞̲͚̬͜ǹ̬͎͎̟̖͇̤t͍̬̤͓̼̭͘ͅi̪̱n͠g̴͉ ͏͉ͅc̬̟h͡a̫̻̯͘o̫̟̖͍̙̝͉s̗̦̲.̨̹͈̣",
              "मनीष منش",
              "पन्ह पन्ह त्र र्च कृकृ ड्ड न्हृे إلا بسم الله",
              "lorem لا بسم الله ipsum 你好1234你好",
              "a\nb\rc\x85\&d\ve\ff\x2028\&g\x2029\&h\r\ni" ]
