module Hegel.Internal where

import Control.Exception
import Control.Monad (forM,when)
import Control.Monad.Reader
import Data.IORef
import Data.ByteString qualified as B
import Data.Word (Word64)
import Data.Text (Text)
import Data.Set qualified as Set
import Hegel.Report
import Hegel.Stream qualified as S
import Hegel.Tape

data Source = Simple | Random S.Stream | Prefix [Value] S.Stream | Replay [Value]
data Node = IntNode !Integer !Integer !Integer | BoolNode !Double !Bool
          | FloatNode !Double !Double !Double !Bool !Bool !Word64
          | BytesNode Int Int B.ByteString | StringNode Int Int [(Int,Int)] Text
          | CloneNode [Node] [(Text,Int,Int)]
          | ContinuationNode !Double !Bool !Bool deriving (Eq,Show)
value :: Node -> Value
value (CloneNode xs _) = Clone (map value xs)
value (FloatNode _ _ _ _ _ x) = IEEE x
value (BytesNode _ _ x) = Bytes x
value (StringNode _ _ _ x) = StringValue x
value (IntNode _ _ x) = Number x
value (BoolNode _ x) = Flag x
value (ContinuationNode _ _ x) = Flag x

data Collection = ListBounds Int Int | Counted Int Bool deriving Eq
data Context = Context { source :: Source, replaying :: Bool, nodes :: [Node], journal :: IORef [Note], position :: !Int, collectionShape :: Maybe Collection, spans :: [(Text,[(Int,Int)])]
                       , depth :: Int, children :: [(Int,TC)], childSpans :: [(Text,Int,Int)] }
type TC = IORef Context
newtype Gen a = Gen (ReaderT TC IO a) deriving newtype (Functor,Applicative,Monad)
newtype Property a = Property (ReaderT TC IO a) deriving newtype (Functor,Applicative,Monad,MonadIO,MonadFail)
data Control = Reject | Overrun | Invalid String deriving Show
instance Exception Control

newContext :: IORef [Note] -> Int -> Source -> Bool -> IO TC
newContext notes d src explicit = newIORef (Context src explicit [] notes 0 Nothing [] d [] [])

-- Freeze at callback exit. A clone occupies its creation slot even if
-- siblings or ancestors draw before the child makes its first choice.
snapshot :: Context -> IO [Node]
snapshot ctx = forM (zip [0..] (reverse ctx.nodes)) $ \(i,n) ->
  case lookup i ctx.children of
    Nothing -> pure n
    Just child -> do
      c <- readIORef child
      xs <- snapshot c
      pure (CloneNode xs (reverse c.childSpans))

newtype Child = Child TC

-- | Allocate an independent stream under the current case.
clone :: Property Child
clone = Property $ ReaderT $ \tc -> do
  ctx <- readIORef tc
  when (ctx.depth >= 100) $ throwIO Overrun
  let split s = let (a,b) = S.branch s in (Random a,Random b)
  (src,next) <- case ctx.source of
    Simple -> pure (Simple,Simple)
    Random s -> pure (split s)
    Prefix [] s -> pure (split s)
    Prefix (Clone xs:vs) s -> let (a,b) = S.branch s in pure (Prefix xs a,Prefix vs b)
    Replay (Clone xs:vs) -> pure (Replay xs,Replay vs)
    _ -> throwIO Overrun
  child <- newContext ctx.journal (ctx.depth+1) src ctx.replaying
  writeIORef tc ctx{source=next,position=ctx.position+1,nodes=CloneNode [] []:ctx.nodes,
                    children=(ctx.position,child):ctx.children,collectionShape=Nothing}
  pure (Child child)

-- | Switch to a child within the same callback. All streams share a
-- single journal, which also identifies the active invocation.
inChild :: Child -> Property a -> Property a
inChild (Child child) (Property action) = Property $ ReaderT $ \parent -> do
  p <- readIORef parent
  c <- readIORef child
  when (p.journal /= c.journal) (throwIO (Invalid "inactive child stream"))
  runReaderT action child

-- During replay the domain can be wide. Only the recorded count
-- determines how many subsequent choices the callback needs.
countLimit :: Int -> Maybe Integer -> Gen ()
countLimit hi count = Gen $ ReaderT $ \tc -> do
  ctx <- readIORef tc
  when (hi < 0 || (hi > 65 && not ctx.replaying)) $
    throwIO (Invalid "count bound outside generation range")
  case (ctx.replaying, ctx.source, count) of
    (True, Replay rest, Just n) | n > toInteger (length rest) -> throwIO Overrun
    _ -> pure ()

-- A collection reducer may run only if this collection occupied the whole tape.
recordCollection :: Collection -> Gen a -> Gen a
recordCollection shape (Gen action) = Gen $ ReaderT $ \tc -> do
  start <- position <$> readIORef tc
  result <- runReaderT action tc
  when (start == 0) $ modifyIORef' tc $ \ctx -> ctx{collectionShape=Just shape}
  pure result

-- Register on entry: enclosing records precede their fields in mutation order.
grouped :: Text -> Gen a -> Gen a
grouped label (Gen action) = Gen $ ReaderT $ \tc -> do
  before <- readIORef tc
  let start = before.position
  when (lookup label before.spans == Nothing) $
    writeIORef tc before{spans=(label,[]):before.spans}
  -- Interrupted primitives still have a pair of empty local spans.
  let labels = case label of
        "integer" -> ["12151622342271564127","4292566895643532246"]
        "boolean" -> ["11831254163728645249","14264759746430117512"]
        _ -> []
      finish = when (before.depth > 0 && not (null labels)) $
        modifyIORef' tc $ \c -> c{childSpans=[(k,start,c.position) | k <- reverse labels] ++ c.childSpans}
  result <- runReaderT action tc `finally` finish
  modifyIORef' tc $ \ctx ->
    let add (key,ranges)
          | key == label = (key,(start,ctx.position):ranges)
          | otherwise = (key,ranges)
    in ctx{spans=map add ctx.spans}
  pure result

groups :: Context -> [[(Int,Int)]]
groups ctx = [g | (_,ranges) <- reverse ctx.spans, let g = Set.toAscList (Set.fromList ranges), length g > 1]

choose :: Value -> Value -> (S.Stream -> (Value,S.Stream)) -> (Value -> Maybe Node) -> Gen Value
choose = chooseWith Nothing

-- Only explicit replay can supply an absent forced continuation.
chooseWith :: Maybe Value -> Value -> Value -> (S.Stream -> (Value,S.Stream)) -> (Value -> Maybe Node) -> Gen Value
chooseWith forced simplest repair draw validate = Gen $ ReaderT $ \tc -> do
  ctx <- readIORef tc
  (x,next) <- case ctx.source of
    Simple -> pure (simplest, Simple)
    Random s -> let (v,t) = draw s in pure (v, Random t)
    Prefix [] s -> let (v,t) = draw s in pure (v, Random t)
    Prefix (v:vs) s -> do
      -- Copying an earlier bound may invalidate a later generated choice.
      -- Only generated prefixes allow repair. Replay remains strict.
      let candidate = case validate v of
            Nothing -> repair
            Just _ -> v
      pure (candidate, Prefix vs s)
    Replay vs | ctx.replaying, Just v <- forced -> pure (v, Replay (drop 1 vs))
    Replay [] -> throwIO Overrun
    Replay (v:vs) -> pure (v, Replay vs)
  case validate x of
    Nothing -> throwIO Overrun
    Just node -> writeIORef tc ctx{source=next,nodes=node:ctx.nodes,position=ctx.position+1,collectionShape=Nothing} >> pure x

-- A forced tree decision reserves one position but does not inspect the
-- recorded value. An exhausted replay can still supply the forced stop.
forcedTreeFlag :: Node -> Gen Bool
forcedTreeFlag node = grouped "bool" $ Gen $ ReaderT $ \tc -> do
  modifyIORef' tc $ \ctx ->
    let next = case ctx.source of
          Replay xs -> Replay (drop 1 xs)
          Prefix xs s -> Prefix (drop 1 xs) s
          other -> other
    in ctx{source=next,nodes=node:ctx.nodes,position=ctx.position+1,collectionShape=Nothing}
  pure False
