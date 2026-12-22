module Hegel.Phase where
data Phase = Explicit | Reuse | Generate | Target | Shrink deriving (Show,Eq,Enum,Bounded)
