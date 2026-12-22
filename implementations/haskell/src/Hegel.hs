module Hegel (Gen,prop,def,check,replay,module Hegel.Property,module Hegel.Settings,
              module Hegel.Report,module Hegel.Phase,module Hegel.Seed,module Hegel.Replay) where
import Data.Default.Class (def)
import Hegel.Gen (Gen)
import Hegel.Phase
import Hegel.Property
import Hegel.Replay
import Hegel.Report
import Hegel.Runner (check,replay)
import Hegel.Seed
import Hegel.Settings

prop :: Show a => Gen a -> (a -> IO ()) -> IO ()
prop g f = check_ def (forEach g f)
