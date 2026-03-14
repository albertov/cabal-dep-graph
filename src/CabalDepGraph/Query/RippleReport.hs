module CabalDepGraph.Query.RippleReport (
    -- * Query
    rippleReport,
) where

import CabalDepGraph.Graph (DepGraph)
import CabalDepGraph.Score.Types (RippleReportResult)

{- | Build full ripple report for all packages.
RIPPLE_REPORT-FR-001 / RIPPLE_REPORT-FR-002
-}
rippleReport :: DepGraph -> RippleReportResult
rippleReport = error "rippleReport: not implemented"
