module CabalDepGraph.Cli
    ( -- * Command
      Command (..)

      -- * CliOptions
    , CliOptions (..)

      -- * Parsers
    , parseCliArgs
    , parseCliText
    ) where

import CabalDepGraph.Output.Types (OutputFormat (..))
import CabalDepGraph.Types (
    AppError (..),
    DeltaRange (..),
    EvolutionRange (..),
    LintConfig (..),
    PackageName,
 )
import Data.Text (Text)
import qualified Data.Text as T

------------------------------------------------------------------------
-- Command
------------------------------------------------------------------------

-- | Top-level subcommand selected by the user.
data Command
    = CmdBlastRadius !PackageName
    | CmdWhyDepends !PackageName !PackageName
    | CmdDepWeight !PackageName
    | CmdDepth !(Maybe PackageName)
    | CmdHubScore !(Maybe PackageName)
    | CmdRippleScore !PackageName
    | CmdRippleReport
    deriving (Show, Eq)

------------------------------------------------------------------------
-- CliOptions
------------------------------------------------------------------------

-- | Fully-parsed CLI options for a single invocation.
data CliOptions = CliOptions
    { cliCommand :: !Command
    , cliDelta :: !(Maybe DeltaRange)
    , cliEvolution :: !(Maybe EvolutionRange)
    , cliOutput :: !OutputFormat
    , cliLint :: !(Maybe LintConfig)
    }
    deriving (Show, Eq)

------------------------------------------------------------------------
-- Parsers (stubbed for RED phase)
------------------------------------------------------------------------

-- | Parse a list of raw argument strings into 'CliOptions'.
--
-- RED STUB: always returns 'Left' so that the RED-phase tests fail
-- behaviourally rather than at compile time.
parseCliArgs :: [String] -> Either AppError CliOptions
parseCliArgs _ = Left (GitError "TODO: parser not implemented")

-- | Convenience wrapper: convert 'Text' args to 'String' first.
parseCliText :: [Text] -> Either AppError CliOptions
parseCliText = parseCliArgs . map T.unpack
