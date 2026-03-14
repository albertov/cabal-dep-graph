module CabalDepGraph.Query.Depth (
    -- * Queries
    graphDepth,
    packageDepth,
) where

import CabalDepGraph.Graph (DepGraph, unDepGraph)
import CabalDepGraph.Score.Types (DepthResult, mkDepthResult)
import CabalDepGraph.Types (AppError (..), PackageName, unPackageName)
import Data.List (foldl', maximumBy, sortBy)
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
DEPTH-EDGE-002: empty graph returns depth 0 with empty critical path.
-}
graphDepth :: DepGraph -> DepthResult
graphDepth graph =
    let fwdMap = unDepGraph graph
        pkgs = Map.keys fwdMap
     in case pkgs of
            [] ->
                -- DEPTH-EDGE-002: empty graph — no packages, so depth is 0 with no path.
                -- Guards against maximumBy: empty structure on degenerate/empty graphs.
                mkDepthResult []
            _ ->
                -- Seed the memo map by visiting every root; shared sub-paths are
                -- computed only once across the entire traversal.
                let (finalMemo, allPathsRev) =
                        foldl'
                            ( \(memo, acc) pkg ->
                                let (result, memo') = memoLongest fwdMap Set.empty memo pkg
                                 in (memo', result : acc)
                            )
                            (Map.empty, [])
                            pkgs
                    -- Reverse to restore left-to-right order matching Map.keys fwdMap,
                    -- preserving original tie-breaking semantics for maximumBy.
                    -- finalMemo is not used after this point; suppress the warning via seq.
                    best = finalMemo `seq` maximumBy (comparing snd) (reverse allPathsRev)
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
                let (path, _) = fst (memoLongest fwdMap Set.empty Map.empty pkg)
                 in Right (mkDepthResult path)
            else
                let suggestions =
                        sortBy
                            (\a b -> compare (unPackageName a) (unPackageName b))
                            (Map.keys fwdMap)
                 in Left (UnknownPackage pkg suggestions)

{- | Memoized longest-path computation.

Computes the longest directed path starting at @pkg@, returning the
updated memo map alongside the result so that callers can thread it
through subsequent calls and amortise repeated sub-path work.

The @visited@ set guards against non-termination if the graph happens
to contain a cycle.  A memoised result is returned immediately without
consulting @visited@, so memoisation and cycle-guarding coexist safely.

Returns @([pkg], 1)@ for a leaf (no unvisited neighbours).
-}
memoLongest ::
    Map PackageName (Set PackageName) ->
    -- ^ Forward adjacency map.
    Set PackageName ->
    -- ^ Visited set (cycle guard).
    Map PackageName ([PackageName], Int) ->
    -- ^ Memo cache keyed by package.
    PackageName ->
    -- ^ Starting package.
    (([PackageName], Int), Map PackageName ([PackageName], Int))
memoLongest fwdMap visited memo pkg =
    case Map.lookup pkg memo of
        Just cached -> (cached, memo)
        Nothing
            | Set.member pkg visited ->
                -- Cycle detected: return a unit path without caching so
                -- the real answer can still be found via a different route.
                (([pkg], 1), memo)
            | otherwise ->
                let visited' = Set.insert pkg visited
                    neighbours = maybe [] Set.toList (Map.lookup pkg fwdMap)
                    unvisitedNeighbours = filter (`Set.notMember` visited) neighbours
                 in case unvisitedNeighbours of
                        [] ->
                            let result = ([pkg], 1)
                             in (result, Map.insert pkg result memo)
                        ns ->
                            -- Thread memo through all children, accumulating
                            -- sub-path results left-to-right.
                            let (childPathsRev, memo') =
                                    foldl'
                                        ( \(acc, m) n ->
                                            let (r, m') = memoLongest fwdMap visited' m n
                                             in (r : acc, m')
                                        )
                                        ([], memo)
                                        ns
                                -- Reverse to restore Set.toList order, preserving
                                -- tie-breaking semantics for maximumBy.
                                (bestChildPath, bestLen) = maximumBy (comparing snd) (reverse childPathsRev)
                                result = (pkg : bestChildPath, bestLen + 1)
                             in (result, Map.insert pkg result memo')
