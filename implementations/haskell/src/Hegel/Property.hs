module Hegel.Property (Property,Child,clone,inChild,forAll,forAllWith,forAllSilent,forEach,forEachWith,
                       check_,annotate,annotateShow,assume,discard,assert) where

import Control.Exception (throwIO)
import Control.Monad (unless)
import Control.Monad.Reader
import Data.IORef
import Data.Text (Text)
import Data.Text qualified as T
import Hegel.Internal
import Hegel.Report
import Hegel.Runner
import Hegel.Settings

forAllSilent :: Gen a -> Property a
forAllSilent (Gen gen) = Property gen
forAll :: Show a => Gen a -> Property a
forAll = forAllWith (T.pack . show)
forAllWith :: (a -> Text) -> Gen a -> Property a
forAllWith render gen = do
  x <- forAllSilent gen
  record (Note Drawn (render x))
  pure x
record :: Note -> Property ()
record n = Property $ ReaderT $ \tc -> readIORef tc >>= \s -> modifyIORef' s.journal (n:)
annotate :: Text -> Property ()
annotate = record . Note Annotation
annotateShow :: Show a => a -> Property ()
annotateShow = annotate . T.pack . show
forEach :: Show a => Gen a -> (a -> IO ()) -> Property ()
forEach = forEachWith (T.pack . show)
forEachWith :: (a -> Text) -> Gen a -> (a -> IO ()) -> Property ()
forEachWith render g f = forAllWith render g >>= liftIO . f
assume :: MonadIO m => Bool -> m ()
assume b = unless b discard
discard :: MonadIO m => m a
discard = liftIO (throwIO Reject)
assert :: MonadIO m => Bool -> Text -> m ()
assert b msg = unless b (liftIO (fail (T.unpack msg)))
check_ :: Settings -> Property () -> IO ()
check_ opts body = do
  r <- check opts body
  case r.result of
    Ok -> pure ()
    Aborted (Errored e) -> throwIO e
    _ -> throwIO (PropertyFailed r)
