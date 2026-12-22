module Hegel.Settings where

import Data.Default.Class
import Hegel.Phase
import Hegel.Seed

data HealthCheck = FilterTooMuch deriving (Eq,Show)
data Database = DatabaseDisabled deriving (Eq,Show)
data Verbosity = Quiet deriving (Eq,Show)
data Settings = Settings
  { seed :: Maybe Seed, testCases :: Maybe Int, phases :: Maybe [Phase]
  , suppressHealthCheck :: Maybe [HealthCheck], printBlob :: Maybe Bool
  , database :: Maybe Database, derandomize :: Maybe Bool
  , verbosity :: Maybe Verbosity, reportMultipleFailures :: Maybe Bool
  } deriving (Eq,Show)
defaultSettings :: Settings
defaultSettings = Settings Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing Nothing
instance Default Settings where def = defaultSettings
