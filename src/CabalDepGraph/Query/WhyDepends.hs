module CabalDepGraph.Query.WhyDepends (
    -- * Query
    whyDepends,
) where

import CabalDepGraph.Graph (DepGraph, unDepGraph)
import CabalDepGraph.Score.Types (WhyDependsResult, mkWhyDependsResult)
import CabalDepGraph.Types (AppError (..), PackageName, unPackageName)
import Data.List (sortBy)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set

{- | Find all dependency paths from @source@ to @target@ in the graph.

Returns @Left (UnknownPackage …)@ when either @source@ or @target@
is not a node in the graph.

When @source == target@, returns a single trivial path @[[source]]@.

Otherwise, returns all distinct simple dependency paths from @source@
to @target@ following outgoing edges. Returns @[]@ when no path exists.

WHY_DEPENDS-FR-001 / WHY_DEPENDS-SC-001 / WHY_DEPENDS-SC-002 /
WHY_DEPENDS-SC-003 / WHY_DEPENDS-EDGE-001
-}
whyDepends :: DepGraph -> PackageName -> PackageName -> Either AppError WhyDependsResult
whyDepends graph src tgt =
    let fwdMap = unDepGraph graph
        suggestions =
            sortBy
                (\a b -> compare (unPackageName a) (unPackageName b))
                (Map.keys fwdMap)
     in if not (Map.member src fwdMap)
            then Left (UnknownPackage src suggestions)
            else
                if not (Map.member tgt fwdMap)
                    then Left (UnknownPackage tgt suggestions)
                    else
                        let paths
                                | src == tgt = [[src]]
                                | otherwise = findAllPaths fwdMap src tgt
                         in Right (mkWhyDependsResult src tgt paths False 0)

{- | Find all simple dependency paths from @start@ to @goal@ in the
forward adjacency map using DFS with a visited set to prevent cycles.
-}
findAllPaths ::
    Map.Map PackageName (Set.Set PackageName) ->
    PackageName ->
    PackageName ->
    [[PackageName]]
findAllPaths fwdMap start goal = go (Set.singleton start) start
  where
    go visited current =
        let neighbours =
                maybe [] Set.toList (Map.lookup current fwdMap)
            unvisited = filter (`Set.notMember` visited) neighbours
         in concatMap (step visited current) unvisited

    step visited current neighbour
        | neighbour == goal = [[current, goal]]
        | otherwise =
            let visited' = Set.insert neighbour visited
                subPaths = go visited' neighbour
             in map (current :) subPaths
