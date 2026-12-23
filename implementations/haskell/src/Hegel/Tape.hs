module Hegel.Tape (Value(..), encode, decode) where

import Codec.Compression.Zlib qualified as Z
import Control.Exception
import Control.Monad
import Data.Binary.Get
import Data.Binary.Put
import Data.Word (Word32, Word64)
import Data.Bits
import Data.Char (chr)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.ByteString qualified as B
import Data.ByteString.Base64 qualified as Base64
import Data.ByteString.Lazy qualified as L
import Hegel.ShortDeflate qualified as Short
import Hegel.Stream (width)

data Value = Number !Integer | Flag !Bool | IEEE !Word64 | Bytes B.ByteString | StringValue T.Text | RawText [Word32] | Clone [Value] deriving (Eq,Ord,Show)

encode :: [Value] -> B.ByteString
encode values = Base64.encode $ L.toStrict $
  if L.length packed < L.length raw then L.cons 1 packed else L.cons 0 raw
  where
    raw = runPut (putWord32le (fromIntegral (length values)) >> mapM_ item values)
    packed = if L.length raw <= fromIntegral Short.maxSize then maybe (Z.compress raw) L.fromStrict (Short.pack (L.toStrict raw)) else Z.compress raw
    item (IEEE bits) = putWord8 2 >> putWord64le bits
    item (Bytes s) = putWord8 3 >> putWord32le (fromIntegral (B.length s)) >> putByteString s
    item (StringValue s) = putWord8 4 >> putWord32le (fromIntegral (T.length s)) >> putByteString (TE.encodeUtf32LE s)
    item (RawText xs) = putWord8 4 >> putWord32le (fromIntegral (length xs)) >> mapM_ putWord32le xs
    item (Clone xs) = putWord8 5 >> putWord32le (fromIntegral (length xs)) >> mapM_ item xs
    item (Flag b) = putWord8 1 >> putWord8 (if b then 1 else 0)
    item (Number x) = do
      let n = width x `div` 8 + 1
      putWord8 0 >> putWord8 10 >> putWord32le (fromIntegral n)
      mapM_ (putWord8 . fromInteger . shiftR x) [0,8..8*n-1]

decode :: B.ByteString -> IO (Maybe [Value])
decode input | B.length input > 2*limit = pure Nothing
decode input = case Base64.decode input >>= maybe (Left "empty") Right . B.uncons of
  Right (0,b) -> parse (L.fromStrict b)
  Right (1,b) -> parse (Z.decompress (L.fromStrict b))
  _ -> pure Nothing
  where
    parse stream = do
      raw <- evaluate (L.toStrict (L.take (fromIntegral limit+1) stream))
      if B.length raw > limit then pure Nothing else
        case runGetOrFail (tape 0) (L.fromStrict raw) of
          Left _ -> pure Nothing
          Right (_,_,xs) -> pure (Just xs)
    tape :: Int -> Get [Value]
    tape depth = do
      when (depth > 100) (fail "clone depth")
      count <- fromIntegral <$> getWord32le
      when (count > limit `div` 2) (fail "oversized tape")
      replicateM count (item depth)
    item depth = getWord8 >>= \case
      2 -> IEEE <$> getWord64le
      3 -> do
        n <- fromIntegral <$> getWord32le
        when (n > limit) (fail "oversized byte string")
        Bytes <$> getByteString n
      4 -> do
        n <- fromIntegral <$> getWord32le
        when (n > limit `div` 4) (fail "oversized text")
        -- An unused suffix can contain non-scalar words. Read every
        -- declared word, but only expose scalar sequences as text draws.
        xs <- replicateM n getWord32le
        let scalar x = x <= 0x10ffff && (x < 0xd800 || x > 0xdfff)
        pure $ if all scalar xs
          then StringValue (T.pack (map (chr . fromIntegral) xs))
          else RawText xs
      5 -> Clone <$> tape (depth+1)
      1 -> Flag . (/=0) <$> getWord8
      0 -> do
        tag <- getWord8
        n <- case tag of
          10 -> fromIntegral <$> getWord32le
          t | t < 10 -> pure (bit (fromIntegral t `mod` 5))
          _ -> fail "bad integer tag"
        when (n > limit) (fail "oversized integer")
        b <- getByteString n
        let x = B.foldr (\w acc -> shiftL acc 8 + fromIntegral w) 0 b
            signed = tag == 10 || tag < 5
        pure $ Number $ if signed && n > 0 && testBit x (8*n-1) then x-bit (8*n) else x
      _ -> fail "unsupported choice"
limit :: Int
limit = 16*1024*1024
