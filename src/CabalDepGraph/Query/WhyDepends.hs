module CabalDepGraph.Query.WhyDepends (
    -- * Query
    whyDepends,
) where

import CabalDepGraph.Graph (DepGraph, unDepGraph)
import CabalDepGraph.Score.Types (WhyDependsResult, mkWhyDependsResult)
import CabalDepGraph.Types (AppError (..), PackageName, unPackageName)
import Data.List (foldl', sortBy)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set

{- | Maximum number of paths to return from 'whyDepends'.

WHY_DEPENDS-EDGE-003: Path enumeration is capped at this limit to prevent
combinatorial explosion on highly-connected graphs.
-}
maxWhyDependsPaths :: Int
maxWhyDependsPaths = 100

{- | Find all dependency paths from @source@ to @target@ in the graph.

Returns @Left (UnknownPackage …)@ when either @source@ or @target@
is not a node in the graph.

When @source == target@, returns a single trivial path @[[source]]@.

Otherwise, returns at most 'maxWhyDependsPaths' distinct simple dependency
paths from @source@ to @target@ following outgoing edges. When the total
number of paths exceeds the cap, 'wdTruncated' is @True@ and
'wdTruncatedCount' reports a __lower bound__ on the number of paths that
were omitted. The count is exact when total paths ≤ @cap + 1@; for
highly-connected graphs with many more paths, exploration terminates
early and the omitted count reflects only the paths discovered before
termination.

Returns @[]@ when no path exists.

WHY_DEPENDS-FR-001 / WHY_DEPENDS-SC-001 / WHY_DEPENDS-SC-002 /
WHY_DEPENDS-SC-003 / WHY_DEPENDS-EDGE-001 / WHY_DEPENDS-EDGE-003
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
                        if src == tgt
                            then Right (mkWhyDependsResult src tgt [[src]] False 0)
                            else
                                let (cappedPaths, totalCount) =
                                        findPathsBounded fwdMap src tgt maxWhyDependsPaths
                                    isTruncated = totalCount > maxWhyDependsPaths
                                    truncatedCount =
                                        if isTruncated
                                            then totalCount - maxWhyDependsPaths
                                            else 0
                                 in Right (mkWhyDependsResult src tgt cappedPaths isTruncated truncatedCount)

{- | Find simple dependency paths from @start@ to @goal@, collecting at most
@cap@ paths. Also returns the total number of paths found (may exceed @cap@).

Uses DFS with a visited set to prevent cycles and a remaining-capacity
parameter to achieve true early termination. Once @cap + 1@ paths have been
found, subtree exploration stops immediately — no further recursive calls
are made. This prevents combinatorial explosion on highly-connected graphs.

The returned count is a __lower bound__ on the total number of paths: it is
exact when total paths ≤ @cap + 1@, but for graphs with many more paths only
@cap + 1@ will be reported (since exploration stopped at that point).

WHY_DEPENDS-EDGE-003 / WHY_DEPENDS-SC-008
-}
findPathsBounded ::
    Map.Map PackageName (Set.Set PackageName) ->
    PackageName ->
    PackageName ->
    Int ->
    ([[PackageName]], Int)
findPathsBounded fwdMap start goal cap =
    let (paths, total) = go (cap + 1) (Set.singleton start) start
     in (take cap paths, total)
  where
    -- | @go remaining visited current@ returns up to @remaining@ paths
    -- from @current@ to @goal@, and the count of paths found (capped at
    -- @remaining@). When @remaining <= 0@, returns immediately.
    go :: Int -> Set.Set PackageName -> PackageName -> ([[PackageName]], Int)
    go remaining _ _ | remaining <= 0 = ([], 0)
    go remaining visited current =
        let neighbours = maybe [] Set.toList (Map.lookup current fwdMap)
            unvisited = filter (`Set.notMember` visited) neighbours
         in foldl' (stepFold remaining visited current) ([], 0) unvisited

    stepFold ::
        Int ->
        Set.Set PackageName ->
        PackageName ->
        ([[PackageName]], Int) ->
        PackageName ->
        ([[PackageName]], Int)
    stepFold remaining visited current (accPaths, accCount) neighbour
        | accCount >= remaining = (accPaths, accCount)
        | otherwise =
            let (newPaths, newCount) = step (remaining - accCount) visited current neighbour
             in (accPaths <> newPaths, accCount + newCount)

    step ::
        Int ->
        Set.Set PackageName ->
        PackageName ->
        PackageName ->
        ([[PackageName]], Int)
    step _ _ current neighbour
        | neighbour == goal = ([[current, goal]], 1)
    step remaining visited current neighbour =
        let visited' = Set.insert neighbour visited
            (subPaths, subCount) = go remaining visited' neighbour
            prefixed = map (current :) subPaths
         in (prefixed, subCount)
