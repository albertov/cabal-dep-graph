module CabalDepGraph.Output.Types
    ( -- * OutputFormat
      OutputFormat (..)
      -- * ColorMode
    , ColorMode (..)
    ) where

-- | How to render output.
data OutputFormat
    = Terminal !ColorMode
    | Json
    | Html
    deriving (Show, Eq)

-- | Terminal color mode.
data ColorMode
    = Color
    | NoColor
    | Auto
    deriving (Show, Eq, Ord, Enum, Bounded)
