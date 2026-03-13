{- | HTML renderers for query result types.

OUTPUT_MODES-FR-004: The CLI SHALL support --html mode that emits self-contained
HTML markup for each command.

OUTPUT_MODES-FR-005: The ripple-report HTML output SHALL include accessible table
semantics and labelling (scope attributes, aria-label).

All renderers are pure, deterministic, and return 'Data.Text.Text'.
-}
module CabalDepGraph.Output.Html (
    renderBlastRadiusHtml,
    renderWhyDependsHtml,
    renderDepthHtml,
    renderHubScoreHtml,
    renderGraphBuildHtml,
    renderRippleReportHtml,
) where

import CabalDepGraph.Build (GraphBuildResult)
import CabalDepGraph.Score.Types (
    BlastRadiusResult,
    DepthResult,
    HubScoreResult,
    RippleReportResult,
    WhyDependsResult,
 )
import Data.Text (Text)

------------------------------------------------------------------------
-- Stubs
------------------------------------------------------------------------

{- | Render a 'BlastRadiusResult' as self-contained HTML markup.

OUTPUT_MODES-FR-004
-}
renderBlastRadiusHtml :: BlastRadiusResult -> Text
renderBlastRadiusHtml _ = ""

{- | Render a 'WhyDependsResult' as self-contained HTML markup.

OUTPUT_MODES-FR-004
-}
renderWhyDependsHtml :: WhyDependsResult -> Text
renderWhyDependsHtml _ = ""

{- | Render a 'DepthResult' as self-contained HTML markup.

OUTPUT_MODES-FR-004
-}
renderDepthHtml :: DepthResult -> Text
renderDepthHtml _ = ""

{- | Render a 'HubScoreResult' as self-contained HTML markup.

OUTPUT_MODES-FR-004
-}
renderHubScoreHtml :: HubScoreResult -> Text
renderHubScoreHtml _ = ""

{- | Render a 'GraphBuildResult' as self-contained HTML markup.

OUTPUT_MODES-FR-004
-}
renderGraphBuildHtml :: GraphBuildResult -> Text
renderGraphBuildHtml _ = ""

{- | Render a 'RippleReportResult' as self-contained HTML markup with
accessible table semantics.

OUTPUT_MODES-FR-004 / OUTPUT_MODES-FR-005
-}
renderRippleReportHtml :: RippleReportResult -> Text
renderRippleReportHtml _ = ""
