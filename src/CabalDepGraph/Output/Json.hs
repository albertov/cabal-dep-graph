-- | JSON renderers for query result types.
--
-- OUTPUT_MODES-FR-003: The CLI SHALL support --json mode that emits
-- machine-readable output with a stable, documented schema for each command.
-- JSON outputs SHALL include all data available in terminal mode.
--
-- All renderers are pure, deterministic, and return 'Data.Aeson.Value'.
module CabalDepGraph.Output.Json
    ( renderBlastRadiusResult
    , renderWhyDependsResult
    , renderDepthResult
    , renderHubScoreResult
    , renderGraphBuildResult
    , renderRippleReportResult
    ) where

import CabalDepGraph.Build (GraphBuildResult)
import CabalDepGraph.Score.Types
    ( BlastRadiusResult
    , DepthResult
    , HubScoreResult
    , RippleReportResult
    , WhyDependsResult
    )
import Data.Aeson (Value (..))

-- | Render a 'BlastRadiusResult' as a JSON object.
--
-- Schema: @{ "package": String, "count": Int, "packages": [String] }@
-- where @"packages"@ is sorted deterministically (ascending).
--
-- OUTPUT_MODES-FR-003 / OUTPUT_MODES-SC-006
renderBlastRadiusResult :: BlastRadiusResult -> Value
renderBlastRadiusResult _ = Null

-- | Render a 'WhyDependsResult' as a JSON object.
--
-- Schema: @{ "source": String, "target": String, "paths": [[String]], "truncated": Bool }@
--
-- OUTPUT_MODES-FR-003 / OUTPUT_MODES-SC-006
renderWhyDependsResult :: WhyDependsResult -> Value
renderWhyDependsResult _ = Null

-- | Render a 'DepthResult' as a JSON object.
--
-- Schema: @{ "depth": Int, "criticalPath": [String] }@
--
-- OUTPUT_MODES-FR-003 / OUTPUT_MODES-SC-006
renderDepthResult :: DepthResult -> Value
renderDepthResult _ = Null

-- | Render a 'HubScoreResult' as a JSON object.
--
-- Schema: @{ "package": String, "score": Int, "fanIn": Int, "fanOut": Int }@
--
-- OUTPUT_MODES-FR-003 / OUTPUT_MODES-SC-006
renderHubScoreResult :: HubScoreResult -> Value
renderHubScoreResult _ = Null

-- | Render a 'GraphBuildResult' as a JSON object.
--
-- Schema (ParseClean):
-- @{ "graph": Object, "cabalPaths": [String], "parseReport": { "status": "clean", "errors": [] } }@
--
-- Schema (ParseWithErrors):
-- @{ "graph": Object, "cabalPaths": [String], "parseReport": { "status": "errors", "errors": [{ "path": String, "message": String }] } }@
--
-- OUTPUT_MODES-FR-003 / OUTPUT_MODES-SC-006
renderGraphBuildResult :: GraphBuildResult -> Value
renderGraphBuildResult _ = Null

-- | Render a 'RippleReportResult' as a JSON object.
--
-- Schema:
-- @{ "summary": { "totalPackages": Int, "totalEdges": Int, "graphDepth": Int, "totalRipple": Int },@
-- @  "rows": [{ "name": String, "rippleScore": Int, "blastRadius": Int, "modules": Int, "fanIn": Int, "fanOut": Int }] }@
--
-- OUTPUT_MODES-FR-003 / OUTPUT_MODES-SC-006
renderRippleReportResult :: RippleReportResult -> Value
renderRippleReportResult _ = Null
