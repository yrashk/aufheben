module Main where

import Control.Exception
import Control.Monad
import Control.Monad.IO.Class
import Data.Aeson qualified as J
import Data.Aeson ((.=))
import Data.Aeson.Encoding qualified as E
import Data.Foldable (toList)
import Data.Aeson.KeyMap qualified as KM
import Data.ByteString.Lazy.Char8 qualified as B
import Data.ByteString qualified as BS
import Data.ByteString.Base64 qualified as Base64
import Data.Text.Encoding qualified as TE
import Data.Bits
import Data.Word
import Numeric (showHex)
import GHC.Float (castDoubleToWord64,castWord64ToDouble)
import Data.Function
import Data.IORef
import Data.List.NonEmpty qualified as NE
import Data.Text qualified as T
import Hegel qualified as H
import Hegel.Gen qualified as G
import Hegel.Runner qualified as R
import System.Directory
import System.Environment
import System.FilePath
import System.IO

get :: J.FromJSON a => J.Object -> J.Key -> a -> a
get o k fallback = case KM.lookup k o of
  Nothing -> fallback
  Just v -> case J.fromJSON v of
    J.Success x -> x
    J.Error e -> error e

num :: J.Object -> J.Key -> Integer
num o k = case get o k J.Null of
  J.Array a -> case foldr (:) [] a of
    [J.String "integer",J.String s] -> read (T.unpack s)
    _ -> error "bad integer"
  _ -> get o k 0

wire :: Integer -> J.Value
wire x | abs x >= 9223372036854775808 = J.toJSON ["integer", T.pack (show x)]
       | otherwise = J.toJSON x

bytesValue :: BS.ByteString -> J.Value
bytesValue b = J.toJSON ["bytes", TE.decodeUtf8 (Base64.encode b)]

floatWire :: Double -> J.Value
floatWire x
  | isNaN x || isInfinite x || isNegativeZero x =
      J.toJSON [J.String "float",wire (toInteger (castDoubleToWord64 x))]
  | otherwise = J.toJSON x

node :: R.Node -> J.Value
node (R.CloneNode xs spans) = J.object
  ["type" .= J.String "clone","value" .= map node xs,"was_forced" .= False,
   "constraints" .= J.object ["spans" .= [(label,a,b,False) | (label,a,b) <- spans]]]
node (R.FloatNode lo hi tiny nan inf bits) = J.object
  ["type" .= J.String "float","value" .= floatWire (castWord64ToDouble bits),
   "was_forced" .= False,"constraints" .= J.object
   ["min_value" .= floatWire lo,"max_value" .= floatWire hi,
    "smallest_nonzero_magnitude" .= tiny,"allow_nan" .= nan,"allow_infinity" .= inf]]
node (R.BytesNode lo hi x) = J.object ["type" .= J.String "bytes","value" .= bytesValue x,
    "was_forced" .= False,"constraints" .= J.object ["min_size" .= lo, "max_size" .= hi]]
node (R.StringNode lo hi rs x) = J.object ["type" .= J.String "string","value" .= x,
    "was_forced" .= False,"constraints" .= J.object ["min_size" .= lo, "max_size" .= hi,"intervals" .= rs]]
node (R.IntNode l h x) = J.object ["type" .= J.String "integer","value" .= wire x,
    "was_forced" .= False,"constraints" .= J.object ["min_value" .= wire l,"max_value" .= wire h,
    "shrink_towards" .= (0::Int),"weights" .= J.Null]]
node (R.BoolNode p x) = booleanNode p (p == 0 || p == 1) x
node (R.ContinuationNode p forced x) = booleanNode p forced x

booleanNode :: Double -> Bool -> Bool -> J.Value
booleanNode p forced x = J.object ["type" .= J.String "boolean","value" .= x,
    "was_forced" .= forced,"constraints" .= J.object ["p" .= p]]

kind :: J.Object -> T.Text
kind p = get p "kind" ""

bounded :: (Bounded a, Integral a) => G.IntegralBuilder a -> Integer -> Integer -> G.Gen Integer
bounded builder l h = toInteger <$> (builder & G.min (fromInteger l) & G.max (fromInteger h) & G.build)

ints :: Integer -> Integer -> G.Gen Integer
ints l h
  | l >= 0 && h <= 255 = bounded G.word8 l h
  | l >= -128 && h <= 127 = bounded G.int8 l h
  | l >= 0 && h <= 65535 = bounded G.word16 l h
  | l >= -32768 && h <= 32767 = bounded G.int16 l h
  | l >= 0 && h <= 4294967295 = bounded G.word32 l h
  | l >= -2147483648 && h <= 2147483647 = bounded G.int32 l h
  | l >= 0 && h <= 18446744073709551615 = bounded G.word64 l h
  | l >= -9223372036854775808 && h <= 9223372036854775807 = bounded G.int64 l h
  | otherwise = G.integer l h

parts :: J.Object -> [J.Object]
parts p = get p "parts" []

shape :: J.Object -> T.Text
-- The outer span groups generators by type. Fair and weighted flags
-- both use G.bool. Their probabilities are checked at copy time.
shape p | kind p == "weighted" = "boolean"
shape p = kind p <> case kind p of
  "tuple" -> children
  "branch" -> children
  "sequence" -> "(" <> shape (get p "element" KM.empty) <> ")"
  _ -> ""
  where children = "(" <> T.intercalate "," (map shape (parts p)) <> ")"

-- Counted programs expose multiple top-level draws, so they cannot
-- appear as one child of a portable tuple or sequence.
countedProgram :: Bool -> J.Object -> Bool
countedProgram replay p =
  (kind p == "counted" || kind p == "counted-sum") && num p "lo" == 0 &&
  num p "hi" >= 0 && num p "hi" <= (if replay then toInteger (maxBound :: Int) else 65) &&
  (not (KM.member "multiple_of" p) || num p "multiple_of" > 0)

supported :: J.Object -> Bool
supported p = case kind p of
  "streams" -> True
  "tree" -> get p "depth" (-1::Int) >= 0 && get p "leaves" (0::Int) > 0
  "tuple" -> all supported (parts p)
  "branch" -> all supported (parts p)
  "sequence" -> supported (get p "element" KM.empty)
  "list" -> not (KM.member "fail_at" p) ||
            (num p "lo" == 0 && (num p "minimum" < num p "maximum" ||
             (num p "minimum" == 2 && num p "maximum" == 2)))
  "ipv4" -> not (KM.member "base" p) || (num p "base" >= 0 && num p "base" < bit 32)
  "ipv6" -> True
  "uuid" -> True
  "float" -> get p "width" (0::Int) `elem` [32,64]
  "binary" -> validSize p
  "text" -> validSize p
  "characters" -> get p "codec" (""::T.Text) `elem` ["ascii","latin-1","iso-8859-1","utf-8"]
  "filter" -> num p "divisor" > 0
  "flatmap" -> num p "lo" >= 0 && num p "hi" <= toInteger (maxBound :: Int)
  k -> k `elem` ["boolean","weighted","integer","affine","dependent","constant","sample","unique","set",
                 "permutation","subsequence","dict"]

validSize :: J.Object -> Bool
validSize p = lo>=0 && lo<=hi && hi<=1024
  where lo = num p "minimum"
        hi = num p "maximum"

format4 :: Word32 -> T.Text
format4 x = T.intercalate "." [T.pack (show (shiftR x n .&. 255)) | n <- [24,16,8,0]]

hex128 :: Integer -> T.Text
hex128 x = T.justifyRight 32 '0' (T.pack (showHex x ""))

generator :: J.Object -> G.Gen (J.Value,Integer)
generator p = case kind p of
  "float" ->
    let bound k = case KM.lookup k p of
          Just (J.String "-0.0") -> Just (-0.0)
          _ -> get p k Nothing
        draw x = json ["f64",T.justifyRight 16 '0' (T.pack (showHex (castDoubleToWord64 x) ""))]
    in draw <$> G.floating (get p "width" 64) (bound "lo") (bound "hi")
                  (get p "lo_open" False) (get p "hi_open" False) True True
  "binary" -> json . bytesValue <$> G.binary lo hi
  "text" -> json <$> G.text (get p "alphabet" Nothing) lo hi
  "characters" ->
    let limit = case get p "codec" (""::T.Text) of
          "ascii" -> 127
          "utf-8" -> 0x10ffff
          _ -> 255
    in json . T.singleton <$> G.characters (get p "min_codepoint" 0) (get p "max_codepoint" limit)
           limit (get p "include_characters" "") (get p "exclude_characters" "")
  "tree" -> G.binaryTree (get p "depth" 0) (get p "leaves" 0)
              (single <$> gen) (\a b -> pack [a,b])
  "ipv4" -> json . format4 <$> if KM.member "base" p
    then G.ipv4Network (fromInteger (n "base")) (get p "prefix" (-1))
    else G.ipv4
  "ipv6" | get p "mixed" False -> do
      address <- G.ipAddress
      pure $ json $ case address of
        G.IPv4 x -> format4 x
        G.IPv6 x -> hex128 x
  "ipv6" -> json . hex128 <$> G.ipv6
  "uuid" -> let v = get p "version" 0 in
    json . hex128 <$> G.uuid (if v == 0 then Nothing else Just v) (get p "allow_nil" False)
  "integer" -> single <$> gen
  "affine" -> G.grouped "affine" $ (\x -> single (x*n "scale"+n "offset")) <$> gen
  "boolean" -> flag 0.5
  "weighted" -> flag (get p "p" 0.5)
  "tuple" -> group $ pack <$> traverse generator (parts p)
  "constant" -> G.constant (get p "value" J.Null,0)
  "sample" -> (,0) <$> G.sampledFrom (get p "values" [])
  "branch" -> group $ G.oneOf (map generator (parts p))
  "list" -> group $ (\xs -> (J.toJSON (map wire xs),sum xs)) <$>
    G.list lo hi gen
  "unique" -> group $ (\xs -> (J.toJSON (map wire xs),0)) <$>
    G.uniqueList lo hi gen
  "set" -> group $ (\xs -> (J.toJSON [J.String "set",J.toJSON (map wire (toList xs))],0)) <$>
    G.set lo hi gen
  "filter" -> group $ single <$> G.suchThat gen (\x -> rem x (n "divisor") /= 0)
  "flatmap" -> group $ do
    size <- gen
    flags <- replicateM (fromInteger size) (G.build G.bool)
    pure (J.toJSON (wire size,flags),0)
  "permutation" -> group $ json <$> G.permutation values
  "subsequence" -> group $ json <$> G.subsequence lo hi values
  "dict" -> group $ json <$> G.dictionary lo hi (get p "values" [] :: [T.Text]) (G.build G.bool)
  "sequence" -> collection (generator (get p "element" KM.empty))
  _ -> error "unsupported program"
  where
    group = G.grouped (shape p)
    values = get p "values" [] :: [J.Value]
    lo = get p "minimum" 0
    hi = get p "maximum" (length values)
    json x = (J.toJSON x,0)
    pack xs = (J.toJSON (map fst xs),0)
    collection element = group $ pack <$> G.list lo hi element
    n = num p
    single x = (wire x,x)
    gen = ints (n "lo") (n "hi")
    flag q = (\x -> (J.Bool x,0)) <$> (G.bool & G.weighted q & G.build)

-- Keep completed public draws even when a later replay choice overruns.
streamProgram :: IORef [J.Value] -> J.Object -> H.Property ([J.Value],Integer)
streamProgram draws p = go [Nothing] 0 (get p "steps" ([]::[[J.Value]]))
  where
    go _ total [] = do
      xs <- liftIO (readIORef draws)
      pure (xs,total)
    go owners total ((J.String op:J.Number index:args):rest) = do
      let owner = owners !! truncate index
          atOwner action = maybe action (\c -> H.inChild c action) owner
          record v x = do
            liftIO (modifyIORef' draws (++ [v]))
            go owners (total+x) rest
          bound x = num (KM.singleton "value" x) "value"
      case op of
        "clone" -> do
          child <- atOwner H.clone
          go (owners ++ [Just child]) total rest
        "boolean" -> do
          b <- atOwner (H.forAll (G.build G.bool))
          record (J.Bool b) (if b then 1 else 0)
        "int" -> do
          let (lo,hi) = case args of
                [l,h] -> (bound l,bound h)
                _ -> (num p "lo",num p "hi")
          x <- atOwner (H.forAll (G.integer lo hi))
          record (wire x) x
        _ -> fail "unknown stream step"
    go _ _ _ = fail "invalid stream step"

run :: J.Object -> IO J.Value
run req = do
  let p = get req "program" KM.empty
      n = num p
      replay = get req "op" ("run"::T.Text) == "replay"
      budget = get req "budget" 32
      byTotal = kind p == "counted-sum"
      s = H.def{H.testCases=Just budget,H.seed=Just (H.SeedFixed (fromInteger (num req "seed"))),
                H.phases=if (byTotal || kind p == "streams") && not (get p "shrink" False) then Just [H.Generate] else Nothing,
                H.suppressHealthCheck=Just [H.FilterTooMuch | get p "suppress_filter" False],H.printBlob=Just True}
  when (replay && kind p `elem` ["list","integer","affine","counted","counted-sum"] && not (KM.member "fail_at" p)) (fail "missing replay predicate")
  let validTotal = case KM.lookup "shrink" p of
        Just (J.Bool False) -> n "hi" >= 1 && n "hi" <= 10 && budget <= 24
        Just (J.Bool True) -> (n "fail_at" == 0 && n "hi" <= 65) ||
          (n "fail_at" == 1 && n "hi" >= 1 && n "hi" <= 10 &&
           not (get p "even_only" False) && (not (KM.member "multiple_of" p) || n "multiple_of" == 1))
        _ -> False
  when (byTotal && not replay && (not (KM.member "fail_at" p) || budget < 1 || not validTotal))
    (fail "unsupported total schedule")
  let counted = countedProgram replay p
  unless (counted || supported p || (replay && kind p == "list")) (fail "unsupported program")
  consumed <- newIORef ""
  ref <- newIORef []
  draws <- newIORef []
  let body = do
        liftIO $ writeIORef draws []
        (values,x) <- if counted then do
          xs <- H.forAll (G.counted (fromInteger (n "hi")) (get p "sized" False))
          let count = toInteger (length xs)
          pure (map wire (count:xs),if kind p == "counted-sum" then sum xs else count)
        else if kind p == "streams" then streamProgram draws p
        else if kind p == "dependent" then do
          let endpoints = ints (n "lo") (n "hi")
          a <- H.forAll endpoints
          b <- H.forAll endpoints
          c <- H.forAll (G.dependentInteger (min a b) (max a b))
          pure (map wire [a,b,c],c)
        else do
          (v,y) <- H.forAll (generator p)
          pure ([v],y)
        liftIO $ writeIORef draws values
        H.assume (not (get p "even_only" False) || even x)
        H.assume (not (KM.member "multiple_of" p) || rem x (n "multiple_of") == 0)
        let fails | KM.member "fail_at" p = x >= n "fail_at" && (not (KM.member "fail_through" p) || x <= n "fail_through")
                  | otherwise = replay && kind p /= "streams"
        H.assert (not fails) "counterexample"
      observe phase nodes status accepted = do
        when replay $ writeIORef consumed (R.consumedBlob nodes)
        xs <- if counted && status == R.Interrupted
              then pure [wire x | R.IntNode _ _ x <- nodes]
              else readIORef draws
        let verdict = case status of
              R.Pass -> "pass"
              R.Fail -> "fail"
              R.Interrupted -> "interrupted"
              R.Rejected -> "reject"
            event = J.object $ ["phase" .= phase,"draws" .= xs,"verdict" .= J.String verdict,
                     "choice_nodes" .= if phase == "unreported" then J.Null else J.toJSON (map node nodes)]
                     ++ ["accepted" .= accepted | phase == "shrink"]
        when (byTotal && not replay && get p "shrink" False && n "fail_at" == 1 &&
              phase == "generate" && verdict == "fail" && take 1 (drop 1 xs) == [wire 0])
          (fail "unsupported first reading")
        modifyIORef' ref (event:)
  r <- if replay then R.replayBlob observe (get req "blob" "") body else R.checkWith observe s body
  history <- readIORef ref
  final <- readIORef draws
  let answer result = pure $ J.object ["trace" .= reverse history, "result" .= J.object result]
  case r.result of
    H.Ok -> answer ["status" .= J.String "pass"]
    H.Aborted (H.UnhealthyInput check) -> answer ["status" .= J.String "health_check","check" .= check]
    H.GaveUp _ -> answer ["status" .= J.String "unsatisfiable"]
    H.Failures fs | replay, [event@(J.Object fields)] <- history,
                    KM.lookup "verdict" fields == Just (J.String "pass"),
                    H.Diverged (H.ReplayDivergence H.DidNotReproduce) <- (NE.head fs).failureEvidence -> do
      blob <- readIORef consumed
      pure (J.object ["event" .= event,"blob" .= blob])
    H.Failures fs | f <- NE.head fs, H.Captured e <- f.failureEvidence, e.message == "user error (counterexample)",
                    Just t <- f.failureReplayToken -> do
      let blob = last (T.splitOn ":" (H.encodeReplayToken t))
      if replay then pure (J.object ["event" .= NE.head (NE.fromList history),"blob" .= blob])
                else answer ["status" .= J.String "fail","blob" .= blob,"draws" .= final]
    _ -> fail (show r)

files :: FilePath -> IO [FilePath]
files dir = do
  names <- listDirectory dir
  fmap concat $ forM names $ \name -> do
    let path = dir </> name
    sub <- doesDirectoryExist path
    if sub then files path else pure [path | takeExtension path == ".json"]

verify :: FilePath -> IO ()
verify dir = do
  paths <- files dir
  rows <- fmap concat $ forM paths $ \path -> do
    doc <- B.readFile path >>= either fail pure . decodeInput
    let budget = get (get doc "settings" KM.empty) "test_cases" (32::Int)
    forM (get doc "runs" ([]::[J.Object])) $ \row -> do
      let p = get row "program" KM.empty
          trace = get row "trace" ([]::[J.Value])
          result = get row "result" KM.empty
          check expected actual = unless (expected == actual) $
            fail (show (path,p,num row "seed") ++ take 300 (show actual))
      if not (countedProgram False p || supported p) then pure (0,0,0,1)
      else do
        check (J.object ["trace" .= trace,"result" .= result]) =<<
          run (KM.insert "budget" (J.toJSON (get row "budget" budget)) row)
        count <- case KM.lookup "blob" result of
          Nothing -> pure 0
          Just blob -> do
            check (J.object ["event" .= last trace,"blob" .= blob]) =<<
              run (KM.insert "op" (J.String "replay") (KM.insert "blob" blob row))
            pure 1
        pure (1,length trace,count,0)
  let totals = foldr (\(a,b,c,d) (w,x,y,z) -> (a+w,b+x,c+y,d+z)) (0,0,0,0) rows :: (Int,Int,Int,Int)
  print totals
  case totals of (0,_,_,_) -> fail "empty corpus"; _ -> pure ()

-- Preserve floating probability tokens even at p=0 and p=1.
encode :: J.Value -> J.Encoding
encode (J.Object o) = E.pairs (foldMap field (KM.toList o))
  where
    field (k, J.Number n)
      | k == "p" || KM.lookup "type" o == Just (J.String "float") ||
        KM.member "smallest_nonzero_magnitude" o = E.pair k (E.double (realToFrac n))
    field (k,v) = E.pair k (encode v)
encode (J.Array xs) = E.list encode (toList xs)
encode v = J.toEncoding v

-- Aeson Scientific has no negative zero. Protect the token before decimal
-- parsing, leaving string literals, including escaped quotes, untouched.
decodeInput :: J.FromJSON a => B.ByteString -> Either String a
decodeInput bytes = J.eitherDecode (if "-0.0" `BS.isInfixOf` B.toStrict bytes
                                   then B.pack (protect (B.unpack bytes)) else bytes)
  where
    protect [] = []
    protect ('"':cs) = '"' : quoted cs
    protect ('-':cs) = let (n,rest) = span (`elem` ("0123456789.eE+-"::String)) cs
                       in (if n == "0.0" then "\"-0.0\"" else '-':n) ++ protect rest
    protect (c:cs) = c:protect cs
    quoted [] = []
    quoted ('\\':c:cs) = '\\':c:quoted cs
    quoted ('"':cs) = '"':protect cs
    quoted (c:cs) = c:quoted cs

main :: IO ()
main = getArgs >>= \case
  [dir] -> verify dir
  [] -> hSetBuffering stdout LineBuffering >> loop
  _ -> fail "usage: check [fixture directory]"
  where
    loop = isEOF >>= flip unless (do
      line <- getLine
      let process = do
            req <- either fail pure (decodeInput (B.pack line))
            result <- run req
            evaluate (B.toStrict (E.encodingToLazyByteString (encode result)))
      out <- process `catch` \(e::SomeException) -> pure (B.toStrict (J.encode (J.object ["error" .= displayException e])))
      B.putStrLn (B.fromStrict out)
      loop)
