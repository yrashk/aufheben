module Hegel.Internal where

import Control.Exception
import Control.Monad.Reader
import Data.IORef
import Hegel.Report
import Hegel.Stream qualified as S
import Hegel.Tape

data Source = Simple | Random S.Stream | Prefix [Value] S.Stream | Replay [Value]
data Node = IntNode !Integer !Integer !Integer | BoolNode !Double !Bool deriving (Eq,Show)
value :: Node -> Value
value (IntNode _ _ x) = Number x
value (BoolNode _ x) = Flag x

data Context = Context { source :: Source, nodes :: [Node], journal :: [Note] }
type TC = IORef Context
newtype Gen a = Gen (ReaderT TC IO a) deriving newtype (Functor,Applicative,Monad)
newtype Property a = Property (ReaderT TC IO a) deriving newtype (Functor,Applicative,Monad,MonadIO,MonadFail)
data Control = Reject | Overrun | Invalid String deriving Show
instance Exception Control

choose :: Value -> (S.Stream -> (Value,S.Stream)) -> (Value -> Maybe Node) -> Gen Value
choose simplest draw validate = Gen $ ReaderT $ \tc -> do
  ctx <- readIORef tc
  (x,next) <- case ctx.source of
    Simple -> pure (simplest, Simple)
    Random s -> let (v,t) = draw s in pure (v, Random t)
    Prefix [] s -> let (v,t) = draw s in pure (v, Random t)
    Prefix (v:vs) s -> do
      -- Copying an earlier bound may invalidate a later generated choice.
      -- Only generated prefixes allow repair. Replay remains strict.
      let candidate = case validate v of
            Nothing -> simplest
            Just _ -> v
      pure (candidate, Prefix vs s)
    Replay [] -> throwIO Overrun
    Replay (v:vs) -> pure (v, Replay vs)
  case validate x of
    Nothing -> throwIO Overrun
    Just node -> writeIORef tc ctx{source=next,nodes=node:ctx.nodes} >> pure x
