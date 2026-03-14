module CabalDepGraph.Query.RippleReport (
    -- * Query
    rippleReport,
) where

import CabalDepGraph.Graph (DepGraph, dgModuleCounts, unDepGraph)
import CabalDepGraph.Query.Depth (graphDepth)
import CabalDepGraph.Score.Types (
    DepthResult (..),
    ReportSummary (..),
    RippleReportResult,
    RippleReportRow (..),
    mkRippleReportResult,
    mkRippleScore,
    unRippleScore,
 )
import CabalDepGraph.Types (ModuleCount, PackageName, mkModuleCount, unModuleCount)
import qualified Data.Map.Strict as Map
import Data.Maybe (fromMaybe)
import qualified Data.Set as Set

{- | Build full ripple report for all packages.

Shared structures (reverse-adjacency map, module-count map) are computed
once per call and reused across all per-package rows, reducing the overall
complexity from O(n²) to O(n·α) for the BFS passes.

RIPPLE_REPORT-FR-001 / RIPPLE_REPORT-FR-002
-}
rippleReport :: DepGraph -> RippleReportResult
rippleReport graph =
    let fwdMap = unDepGraph graph
        modCounts = dgModuleCounts graph
        revMap = buildReverseMap fwdMap
        pkgs = Map.keys fwdMap
        rows = map (mkRow fwdMap revMap modCounts) pkgs
        summary = mkSummary graph fwdMap rows
     in mkRippleReportResult summary rows

{- | Build a single report row for a package.

Uses pre-built @fwdMap@, @revMap@, and @modCounts@ to avoid redundant
recomputation across rows.

RIPPLE_REPORT-FR-001
-}
mkRow ::
    Map.Map PackageName (Set.Set PackageName) ->
    Map.Map PackageName (Set.Set PackageName) ->
    Map.Map PackageName ModuleCount ->
    PackageName ->
    RippleReportRow
mkRow fwdMap revMap modCounts pkg =
    let
        -- Blast set: all packages reachable from pkg in reverse graph,
        -- excluding pkg itself.
        blastSet = Set.delete pkg (reachableFrom revMap pkg)
        blastRadius = Set.size blastSet
        -- Ripple score: sum of module counts over blast set.
        rippleTotal =
            Set.foldl'
                (\acc p -> acc + lookupModCount modCounts p)
                0
                blastSet
        -- Fan-in: number of packages that directly list pkg as a dependent.
        fanIn = maybe 0 Set.size (Map.lookup pkg revMap)
        -- Fan-out: number of packages pkg directly depends on.
        fanOut = maybe 0 Set.size (Map.lookup pkg fwdMap)
        -- Module count for this package, defaulting to 0 if absent.
        mc = fromMaybe (mkModuleCount 0) (Map.lookup pkg modCounts)
     in
        RippleReportRow
            { rrName = pkg
            , rrRippleScore = mkRippleScore rippleTotal
            , rrBlastRadius = blastRadius
            , rrModules = mc
            , rrFanIn = fanIn
            , rrFanOut = fanOut
            }

{- | Build summary statistics for the report.

RIPPLE_REPORT-FR-002
-}
mkSummary ::
    DepGraph ->
    Map.Map PackageName (Set.Set PackageName) ->
    [RippleReportRow] ->
    ReportSummary
mkSummary graph fwdMap rows =
    ReportSummary
        { rsTotalPackages = Map.size fwdMap
        , rsTotalEdges = sum (map Set.size (Map.elems fwdMap))
        , rsGraphDepth = drDepth (graphDepth graph)
        , rsTotalRipple = mkRippleScore (sum (map (unRippleScore . rrRippleScore) rows))
        }

{- | Build reverse adjacency map from forward adjacency map.
For each edge A → B in the forward map, add B → A in the reverse map.
-}
buildReverseMap ::
    Map.Map PackageName (Set.Set PackageName) ->
    Map.Map PackageName (Set.Set PackageName)
buildReverseMap fwdMap =
    Map.foldlWithKey' addEdges initMap fwdMap
  where
    -- Initialise with all keys mapped to empty sets (isolated nodes included).
    initMap = Map.map (const Set.empty) fwdMap

    addEdges revMap src =
        Set.foldl' (\m dep -> Map.insertWith Set.union dep (Set.singleton src) m) revMap

{- | Collect all nodes reachable from @start@ in the given adjacency map
using BFS, including @start@ itself.
-}
reachableFrom ::
    Map.Map PackageName (Set.Set PackageName) ->
    PackageName ->
    Set.Set PackageName
reachableFrom adjMap start = go Set.empty [start]
  where
    go visited [] = visited
    go visited (x : xs)
        | Set.member x visited = go visited xs
        | otherwise =
            let visited' = Set.insert x visited
                neighbours = maybe [] Set.toList (Map.lookup x adjMap)
             in go visited' (neighbours <> xs)

-- | Look up the module count for a package, returning 0 if absent.
lookupModCount :: Map.Map PackageName ModuleCount -> PackageName -> Int
lookupModCount modCounts p =
    maybe 0 unModuleCount (Map.lookup p modCounts)
