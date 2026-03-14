module CabalDepGraph.Query.DepWeight (
    -- * Queries
    depWeight,
    depWeightBreakdown,

    -- * Helpers (exposed for testing)
    closureFrom,
    sortBreakdown,
) where

import CabalDepGraph.Graph (DepGraph, moduleCountOf, unDepGraph)
import CabalDepGraph.Score.Types (DepWeightResult, mkDepWeightResult)
import CabalDepGraph.Types (AppError (..), ModuleCount, PackageName, unModuleCount, unPackageName)
import Data.List (sortBy)
import Data.Map.Strict (Map)
import qualified Data.Map.Strict as Map
import Data.Ord (Down (..))
import Data.Set (Set)
import qualified Data.Set as Set

{- | Compute the dependency weight of a package: the sum of module counts for
the package itself plus all transitive internal dependencies, together with a
breakdown and dependency count.

Self is always included in the closure (DEP_WEIGHT-FR-001 / SC-001).

Returns @Left (UnknownPackage …)@ when the package is not a node in the
graph.

DEP_WEIGHT-FR-001 / DEP_WEIGHT-FR-002 / DEP_WEIGHT-EDGE-002
-}
depWeight :: DepGraph -> PackageName -> Either AppError DepWeightResult
depWeight graph pkg = do
    breakdown <- depWeightBreakdown graph pkg
    Right (mkDepWeightResult pkg breakdown)

{- | Compute the per-package module-count breakdown for the dependency closure
of the given package (including self).

Returns @Left (UnknownPackage …)@ when the package is not a node in the
graph.

DEP_WEIGHT-FR-001 / DEP_WEIGHT-FR-002
-}
depWeightBreakdown :: DepGraph -> PackageName -> Either AppError [(PackageName, ModuleCount)]
depWeightBreakdown graph pkg =
    let fwdMap = unDepGraph graph
     in if Map.member pkg fwdMap
            then
                let closure = closureFrom fwdMap pkg
                    -- Collect module counts for every package in the closure.
                    -- Packages without a known module count are omitted (should
                    -- not happen in a well-formed graph, but be defensive).
                    breakdown =
                        sortBreakdown
                            [ (p, mc)
                            | p <- Set.toList closure
                            , Just mc <- [moduleCountOf graph p]
                            ]
                 in Right breakdown
            else
                let suggestions =
                        sortBy
                            (\a b -> compare (unPackageName a) (unPackageName b))
                            (Map.keys fwdMap)
                 in Left (UnknownPackage pkg suggestions)

{- | Compute the full transitive closure of @start@ in the given adjacency map,
including @start@ itself.

Uses BFS to collect all reachable nodes (handles cycles and diamonds — each
node is counted at most once).

DEP_WEIGHT-FR-001 / SC-001 (self-inclusion)
-}
closureFrom :: Map PackageName (Set PackageName) -> PackageName -> Set PackageName
closureFrom adjMap start = go Set.empty [start]
  where
    go visited [] = visited
    go visited (x : xs)
        | Set.member x visited = go visited xs
        | otherwise =
            let visited' = Set.insert x visited
                neighbours = maybe [] Set.toList (Map.lookup x adjMap)
             in go visited' (neighbours <> xs)

{- | Sort a breakdown list: primary key is module count descending, secondary
key is package name ascending (deterministic tie-breaking).

DEP_WEIGHT-FR-002 (deterministic ordering)
-}
sortBreakdown :: [(PackageName, ModuleCount)] -> [(PackageName, ModuleCount)]
sortBreakdown =
    sortBy $ \(na, ma) (nb, mb) ->
        compare (Down (unModuleCount ma)) (Down (unModuleCount mb))
            <> compare (unPackageName na) (unPackageName nb)
