module CabalDepGraph.Query.Depth (
    -- * Queries
    graphDepth,
    packageDepth,
) where

import CabalDepGraph.Graph (DepGraph, unDepGraph)
import CabalDepGraph.Score.Types (DepthResult, mkDepthResult)
import CabalDepGraph.Types (AppError (..), PackageName, unPackageName)
import Data.List (maximumBy, sortBy)
import Data.Map.Strict (Map)
import qualified Data.Map.Strict as Map
import Data.Ord (comparing)
import Data.Set (Set)
import qualified Data.Set as Set

{- | Compute the graph depth: the length (in edges) of the longest directed
path in the entire dependency graph, together with the critical path that
achieves that length.

DEPTH-FR-001: graph-wide longest directed path.
DEPTH-EDGE-001: singleton graph (one package, no deps) returns depth 0 and path [pkg].
-}
graphDepth :: DepGraph -> DepthResult
graphDepth graph =
    let fwdMap = unDepGraph graph
        pkgs = Map.keys fwdMap
        allPaths = map (longestPathFrom fwdMap Set.empty) pkgs
        best = maximumBy (comparing snd) allPaths
     in mkDepthResult (fst best)

{- | Compute the depth of the longest directed path that starts at the given
source package, together with the critical path.

Returns @Left (UnknownPackage …)@ when the package is not a node in the
graph.

DEPTH-FR-002: package-specific longest outgoing directed path.
DEPTH-EDGE-001: single package with no deps reports depth 0 and path [pkg].
-}
packageDepth :: DepGraph -> PackageName -> Either AppError DepthResult
packageDepth graph pkg =
    let fwdMap = unDepGraph graph
     in if Map.member pkg fwdMap
            then
                let (path, _) = longestPathFrom fwdMap Set.empty pkg
                 in Right (mkDepthResult path)
            else
                let suggestions =
                        sortBy
                            (\a b -> compare (unPackageName a) (unPackageName b))
                            (Map.keys fwdMap)
                 in Left (UnknownPackage pkg suggestions)

{- | Compute the longest directed path starting at @start@ in the given
adjacency map, using a visited set to guard against cycles.

Returns the path (list of package names from @start@ to the leaf) and
its length.  The @start@ node is always included, so a leaf with no
dependencies yields @([start], 1)@.
-}
longestPathFrom ::
    Map PackageName (Set PackageName) ->
    Set PackageName ->
    PackageName ->
    ([PackageName], Int)
longestPathFrom fwdMap visited pkg
    | Set.member pkg visited = ([pkg], 1)
    | otherwise =
        let visited' = Set.insert pkg visited
            neighbours = maybe [] Set.toList (Map.lookup pkg fwdMap)
            unvisitedNeighbours = filter (`Set.notMember` visited) neighbours
         in case unvisitedNeighbours of
                [] -> ([pkg], 1)
                ns ->
                    let childPaths = map (longestPathFrom fwdMap visited') ns
                        (bestChildPath, bestLen) = maximumBy (comparing snd) childPaths
                     in (pkg : bestChildPath, bestLen + 1)
