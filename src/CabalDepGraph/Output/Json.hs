{- | JSON renderers for query result types.

OUTPUT_MODES-FR-003: The CLI SHALL support --json mode that emits
machine-readable output with a stable, documented schema for each command.
JSON outputs SHALL include all data available in terminal mode.

All renderers are pure, deterministic, and return 'Data.Aeson.Value'.
-}
module CabalDepGraph.Output.Json (
    renderBlastRadiusResult,
    renderWhyDependsResult,
    renderWhyDependsDeltaResult,
    renderDepthResult,
    renderHubScoreResult,
    renderGraphBuildResult,
    renderRippleReportResult,
    renderDepWeightResult,
    renderRippleScoreResult,
) where

import CabalDepGraph.Build (GraphBuildResult (..), ParseReport (..))
import CabalDepGraph.Graph (unDepGraph)
import CabalDepGraph.Query.WhyDepends (annotateWhyDependsDeltaPaths)
import CabalDepGraph.Score.Types (
    BlastRadiusResult (..),
    DepWeightResult (..),
    DepthResult (..),
    HubScoreResult (..),
    ReportSummary (..),
    RippleReportResult (..),
    RippleReportRow (..),
    RippleScoreResult (..),
    WhyDependsPath (..),
    WhyDependsResult (..),
    WhyPathAnnotation (..),
    unRippleScore,
 )
import CabalDepGraph.Types (
    Delta (..),
    peMessage,
    pePath,
    unModuleCount,
    unPackageName,
 )
import Data.Aeson (Value (..), object, toJSON, (.=))
import Data.Aeson.Key (fromText)
import qualified Data.Aeson.KeyMap as KeyMap
import Data.List (sort, sortOn)
import Data.List.NonEmpty (toList)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import Data.Text (pack)

------------------------------------------------------------------------
-- Renderers
------------------------------------------------------------------------

{- | Render a 'BlastRadiusResult' as a JSON object.

Schema: @{ "package": String, "count": Int, "packages": [String] }@
where @"packages"@ is sorted deterministically (ascending).

OUTPUT_MODES-FR-003 / OUTPUT_MODES-SC-006
-}
renderBlastRadiusResult :: BlastRadiusResult -> Value
renderBlastRadiusResult r =
    object
        [ "package" .= unPackageName (brPackage r)
        , "count" .= brCount r
        , "packages"
            .= sort (map unPackageName (Set.toList (brPackages r)))
        ]

{- | Render a 'WhyDependsResult' as a JSON object.

Schema: @{ "source": String, "target": String, "paths": [[String]], "truncated": Bool, "truncatedCount": Int }@

OUTPUT_MODES-FR-003 / OUTPUT_MODES-SC-006
-}
renderWhyDependsResult :: WhyDependsResult -> Value
renderWhyDependsResult r =
    object
        [ "source" .= unPackageName (wdSource r)
        , "target" .= unPackageName (wdTarget r)
        , "paths"
            .= map (map unPackageName) (wdPaths r)
        , "truncated" .= wdTruncated r
        , "truncatedCount" .= wdTruncatedCount r
        ]

{- | Render a 'DepthResult' as a JSON object.

Schema: @{ "depth": Int, "criticalPath": [String] }@

OUTPUT_MODES-FR-003 / OUTPUT_MODES-SC-006
-}
renderDepthResult :: DepthResult -> Value
renderDepthResult r =
    object
        [ "depth" .= drDepth r
        , "criticalPath" .= map unPackageName (drCriticalPath r)
        ]

{- | Render a 'HubScoreResult' as a JSON object.

Schema: @{ "package": String, "score": Int, "fanIn": Int, "fanOut": Int }@

OUTPUT_MODES-FR-003 / OUTPUT_MODES-SC-006
-}
renderHubScoreResult :: HubScoreResult -> Value
renderHubScoreResult r =
    object
        [ "package" .= unPackageName (hsPackage r)
        , "score" .= hsScore r
        , "fanIn" .= hsFanIn r
        , "fanOut" .= hsFanOut r
        ]

{- | Render a 'GraphBuildResult' as a JSON object.

Schema (ParseClean):
@{ "graph": Object, "cabalPaths": [String], "parseReport": { "status": "clean", "errors": [] } }@

Schema (ParseWithErrors):
@{ "graph": Object, "cabalPaths": [String], "parseReport": { "status": "errors", "errors": [{ "path": String, "message": String }] } }@

OUTPUT_MODES-FR-003 / OUTPUT_MODES-SC-006
-}
renderGraphBuildResult :: GraphBuildResult -> Value
renderGraphBuildResult r =
    object
        [ "graph" .= graphObject
        , "cabalPaths" .= map pack (gbrCabalPaths r)
        , "parseReport" .= parseReportObject (gbrParseReport r)
        ]
  where
    depMap = unDepGraph (gbrGraph r)

    -- Build a JSON object mapping package name → sorted dep array.
    -- Iterate the Map in key order (Map is ordered) for determinism.
    graphObject :: Value
    graphObject =
        Object $
            Map.foldrWithKey
                ( \pkg deps acc ->
                    let key = fromText (unPackageName pkg)
                        depsArr =
                            toJSON
                                ( map unPackageName
                                    . sortOn unPackageName
                                    $ Set.toList deps
                                )
                     in KeyMap.insert key depsArr acc
                )
                KeyMap.empty
                depMap

    parseReportObject :: ParseReport -> Value
    parseReportObject ParseClean =
        object
            [ "status" .= String "clean"
            , "errors" .= ([] :: [Value])
            ]
    parseReportObject (ParseWithErrors errs) =
        object
            [ "status" .= String "errors"
            , "errors"
                .= map
                    ( \e ->
                        object
                            [ "path" .= pack (pePath e)
                            , "message" .= peMessage e
                            ]
                    )
                    (toList errs)
            ]

{- | Render a 'RippleReportResult' as a JSON object.

Schema:
@{ "summary": { "totalPackages": Int, "totalEdges": Int, "graphDepth": Int, "totalRipple": Int },@
@  "rows": [{ "name": String, "rippleScore": Int, "blastRadius": Int, "modules": Int, "fanIn": Int, "fanOut": Int }] }@

OUTPUT_MODES-FR-003 / OUTPUT_MODES-SC-006
-}
renderRippleReportResult :: RippleReportResult -> Value
renderRippleReportResult r =
    object
        [ "summary" .= renderSummary (rrSummary r)
        , "rows" .= map renderRow (rrRows r)
        ]
  where
    renderSummary :: ReportSummary -> Value
    renderSummary s =
        object
            [ "totalPackages" .= rsTotalPackages s
            , "totalEdges" .= rsTotalEdges s
            , "graphDepth" .= rsGraphDepth s
            , "totalRipple" .= unRippleScore (rsTotalRipple s)
            ]

    renderRow :: RippleReportRow -> Value
    renderRow row =
        object
            [ "name" .= unPackageName (rrName row)
            , "rippleScore" .= unRippleScore (rrRippleScore row)
            , "blastRadius" .= rrBlastRadius row
            , "modules" .= unModuleCount (rrModules row)
            , "fanIn" .= rrFanIn row
            , "fanOut" .= rrFanOut row
            ]

{- | Render a delta 'WhyDependsResult' pair as a JSON object, annotating
each path with its delta status (NEW / REMOVED / UNCHANGED).

Schema:
@{ "source": String, "target": String, "annotatedPaths":
   [{ "path": [String], "annotation": "NEW" | "REMOVED" | "UNCHANGED" }] }@

WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005
-}
renderWhyDependsDeltaResult :: Delta WhyDependsResult -> Value
renderWhyDependsDeltaResult delta =
    let baseResult = deltaBase delta
        headResult = deltaHead delta
        annotated = annotateWhyDependsDeltaPaths baseResult headResult
     in object
            [ "source" .= unPackageName (wdSource headResult)
            , "target" .= unPackageName (wdTarget headResult)
            , "annotatedPaths" .= map renderAnnotatedPath annotated
            ]
  where
    renderAnnotatedPath :: WhyDependsPath -> Value
    renderAnnotatedPath wp =
        object
            [ "path" .= map unPackageName (toList (wdpNodes wp))
            , "annotation" .= renderAnnotation (wdpAnnotation wp)
            ]

    renderAnnotation :: WhyPathAnnotation -> String
    renderAnnotation WhyPathNew = "NEW"
    renderAnnotation WhyPathRemoved = "REMOVED"
    renderAnnotation WhyPathUnchanged = "UNCHANGED"

------------------------------------------------------------------------
-- Stub renderers (RED phase — placeholder bodies)
------------------------------------------------------------------------

{- | Render a 'DepWeightResult' as a JSON object.

Schema: @{ "package": String, "totalWeight": Int, "dependencyCount": Int, "breakdown": [{ "package": String, "modules": Int }] }@

DEP_WEIGHT-EDGE-002: full rendering — GREEN phase.
-}
renderDepWeightResult :: DepWeightResult -> Value
renderDepWeightResult r =
    object
        [ "package" .= unPackageName (dwPackage r)
        , "totalWeight" .= unModuleCount (dwTotalWeight r)
        , "dependencyCount" .= dwDependencyCount r
        , "breakdown"
            .= map
                ( \(pkg, mc) ->
                    object
                        [ "package" .= unPackageName pkg
                        , "modules" .= unModuleCount mc
                        ]
                )
                (dwBreakdown r)
        ]

{- | Render a 'RippleScoreResult' as a JSON object.

Schema: @{ "package": String, "rippleScore": Int, "blastRadiusCount": Int, "topContributors": [{ "package": String, "modules": Int }] }@

RIPPLE_SCORE-EDGE-001: full rendering — GREEN phase.
-}
renderRippleScoreResult :: RippleScoreResult -> Value
renderRippleScoreResult r =
    object
        [ "package" .= unPackageName (rsPackage r)
        , "rippleScore" .= unRippleScore (rsScore r)
        , "blastRadiusCount" .= rsBlastRadiusCount r
        , "topContributors"
            .= map
                ( \(pkg, mc) ->
                    object
                        [ "package" .= unPackageName pkg
                        , "modules" .= unModuleCount mc
                        ]
                )
                (rsTopContributors r)
        ]
