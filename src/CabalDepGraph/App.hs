-- | Library-callable entrypoint for the cabal-dep-graph pipeline.
--
-- Provides 'runCliOptions' as a pure-IO dispatch surface that acceptance
-- tests can invoke without shelling out to the binary.
--
-- cabal-graph-9mb.4.5 entrypoint scaffold.
module CabalDepGraph.App (
    -- * Entrypoint
    runCliOptions,
) where

import CabalDepGraph.Cli (CliOptions (..))
import CabalDepGraph.Types (AppError (..))
import Data.Text (Text)

-- | Run the full CLI pipeline for the given 'CliOptions', returning either
-- an 'AppError' or the rendered output 'Text'.
--
-- RED stub: always returns @Left (GitError "acceptance runCliOptions: RED stub")@.
-- Implement dispatch in GREEN phase.
--
-- cabal-graph-9mb.4.5
runCliOptions :: CliOptions -> IO (Either AppError Text)
runCliOptions _opts = pure (Left (GitError "acceptance runCliOptions: RED stub"))
