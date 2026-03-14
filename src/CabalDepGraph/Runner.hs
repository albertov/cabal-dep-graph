{- | Execution dispatch pipeline for CLI commands.

Dispatches a fully-parsed 'CliOptions' to the appropriate query,
renders the result in the requested 'OutputFormat', and returns
either an application error or the final output text plus exit code.

OUTPUT_MODES-FR-006: Lint threshold gating → ExitFailure 1 on violations.
BLAST_RADIUS-EDGE-003: Unknown package → Left (UnknownPackage …).
DEP_WEIGHT-EDGE-002: Unknown package → Left (UnknownPackage …).
RIPPLE_SCORE-EDGE-001: Unknown package → Left (UnknownPackage …).
WHY_DEPENDS-EDGE-002: Unknown package → Left (UnknownPackage …).
-}
module CabalDepGraph.Runner (
    -- * Result type
    RunResult (..),

    -- * Dispatch
    runOnGraph,
) where

import CabalDepGraph.Cli (CliOptions (..), Command (..))
import CabalDepGraph.Graph (DepGraph)
import CabalDepGraph.Output.Html (
    renderBlastRadiusHtml,
    renderDepWeightHtml,
    renderRippleScoreHtml,
    renderWhyDependsHtml,
 )
import CabalDepGraph.Output.Json (
    renderBlastRadiusResult,
    renderDepWeightResult,
    renderRippleScoreResult,
    renderWhyDependsResult,
 )
import CabalDepGraph.Output.Terminal (
    renderBlastRadiusTerminal,
    renderDepWeightTerminal,
    renderRippleScoreTerminal,
    renderWhyDependsTerminal,
 )
import CabalDepGraph.Output.Types (ColorMode (..), OutputFormat (..))
import CabalDepGraph.Query.BlastRadius (blastRadius)
import CabalDepGraph.Query.DepWeight (depWeight)
import CabalDepGraph.Query.RippleScore (rippleScore)
import CabalDepGraph.Query.WhyDepends (whyDepends)
import CabalDepGraph.Types (AppError (..))
import Data.Aeson (Value, encode)
import Data.Text (Text)
import qualified Data.Text.Lazy as TL
import qualified Data.Text.Lazy.Encoding as TLE
import System.Exit (ExitCode (..))

------------------------------------------------------------------------
-- RunResult
------------------------------------------------------------------------

-- | The outcome of a successful dispatch: rendered output and exit code.
data RunResult = RunResult
    { rrOutput :: !Text
    -- ^ Rendered output text (terminal, JSON, or HTML).
    , rrExitCode :: !ExitCode
    -- ^ Exit code: 'ExitSuccess' normally, 'ExitFailure' 1 on lint violations.
    }
    deriving (Show, Eq)

------------------------------------------------------------------------
-- Dispatch
------------------------------------------------------------------------

{- | Dispatch a parsed 'CliOptions' against the given 'DepGraph'.

Returns @Left AppError@ when:
  * The queried package is not in the graph (UnknownPackage with suggestions).
  * Lint config is present but has no thresholds set (LintWithoutThresholds).

Returns @Right RunResult@ on success; 'rrExitCode' is 'ExitFailure' 1
when lint thresholds are violated (OUTPUT_MODES-FR-006).

STUB: All JSON branches encode the Aeson Value; terminal/HTML branches use
stub renderers. Lint gating is not yet wired (returns ExitSuccess always).
-}
runOnGraph :: CliOptions -> DepGraph -> Either AppError RunResult
runOnGraph opts graph =
    case cliCommand opts of
        CmdBlastRadius pkg -> do
            result <- blastRadius graph pkg
            let txt = renderForFormat (cliOutput opts) $
                        TripleR
                            (renderBlastRadiusTerminal NoColor result)
                            (aesonToText (renderBlastRadiusResult result))
                            (renderBlastRadiusHtml result)
            pure (RunResult txt ExitSuccess)
        CmdWhyDepends src tgt -> do
            result <- whyDepends graph src tgt
            let txt = renderForFormat (cliOutput opts) $
                        TripleR
                            (renderWhyDependsTerminal NoColor result)
                            (aesonToText (renderWhyDependsResult result))
                            (renderWhyDependsHtml result)
            pure (RunResult txt ExitSuccess)
        CmdDepWeight pkg -> do
            result <- depWeight graph pkg
            let txt = renderForFormat (cliOutput opts) $
                        TripleR
                            (renderDepWeightTerminal NoColor result)
                            (aesonToText (renderDepWeightResult result))
                            (renderDepWeightHtml result)
            pure (RunResult txt ExitSuccess)
        CmdRippleScore pkg -> do
            result <- rippleScore graph pkg
            let txt = renderForFormat (cliOutput opts) $
                        TripleR
                            (renderRippleScoreTerminal NoColor result)
                            (aesonToText (renderRippleScoreResult result))
                            (renderRippleScoreHtml result)
            pure (RunResult txt ExitSuccess)
        _ ->
            -- Remaining commands (depth, hub-score, ripple-report, help) are
            -- not yet dispatched in this stub.
            pure (RunResult "cabal-dep-graph: command not yet dispatched" ExitSuccess)

------------------------------------------------------------------------
-- Render helpers
------------------------------------------------------------------------

-- | Internal triple of pre-rendered text for each output format.
data RenderedTriple = TripleR !Text !Text !Text

-- | Select and return the correct rendered text for the requested format.
renderForFormat :: OutputFormat -> RenderedTriple -> Text
renderForFormat (Terminal _) (TripleR t _ _) = t
renderForFormat Json (TripleR _ j _) = j
renderForFormat Html (TripleR _ _ h) = h

-- | Encode an Aeson 'Value' to strict 'Text' via UTF-8 lazy ByteString.
aesonToText :: Value -> Text
aesonToText v = TL.toStrict (TLE.decodeUtf8 (encode v))
