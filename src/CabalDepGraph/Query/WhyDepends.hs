module CabalDepGraph.Query.WhyDepends (
    -- * Query
    whyDepends,

    -- * Tree-collapse adapter
    collapseWhyDependsPaths,

    -- * Delta-path annotation adapter
    annotateWhyDependsDeltaPaths,
) where

import CabalDepGraph.Graph (DepGraph, unDepGraph)
import CabalDepGraph.Score.Types (
    WhyDependsPath (..),
    WhyDependsResult (..),
    WhyDependsTreeNode (..),
    WhyPathAnnotation (..),
    mkWhyDependsResult,
 )
import CabalDepGraph.Types (AppError (..), PackageName, unPackageName)
import Data.List (foldl', sortBy)
import Data.List.NonEmpty (NonEmpty)
import qualified Data.List.NonEmpty as NE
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
'wdTruncatedCount' reports the __exact__ number of paths omitted (i.e.
total paths minus the cap), computed by a separate full enumeration pass.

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
                                let cappedPaths = findPathsLimited fwdMap src tgt maxWhyDependsPaths
                                    totalCount = countPathsExact fwdMap src tgt
                                    isTruncated = totalCount > maxWhyDependsPaths
                                    truncatedCount = max 0 (totalCount - maxWhyDependsPaths)
                                 in Right (mkWhyDependsResult src tgt cappedPaths isTruncated truncatedCount)

{- | Find simple dependency paths from @start@ to @goal@, collecting at most
@cap@ paths. Uses DFS with a visited set to prevent cycles. Terminates early
once @cap@ paths have been accumulated (for storage efficiency). Does NOT
count paths beyond the cap.

WHY_DEPENDS-EDGE-003
-}
findPathsLimited ::
    Map.Map PackageName (Set.Set PackageName) ->
    PackageName ->
    PackageName ->
    Int ->
    [[PackageName]]
findPathsLimited fwdMap start goal cap =
    go cap (Set.singleton start) start
  where
    go :: Int -> Set.Set PackageName -> PackageName -> [[PackageName]]
    go remaining _ _ | remaining <= 0 = []
    go remaining visited current =
        let neighbours = maybe [] Set.toList (Map.lookup current fwdMap)
            unvisited = filter (`Set.notMember` visited) neighbours
         in foldl' (stepFold remaining visited current) [] unvisited

    stepFold ::
        Int ->
        Set.Set PackageName ->
        PackageName ->
        [[PackageName]] ->
        PackageName ->
        [[PackageName]]
    stepFold remaining visited current acc neighbour
        | length acc >= remaining = acc
        | otherwise =
            let room = remaining - length acc
                newPaths = step room visited current neighbour
             in acc <> newPaths

    step ::
        Int ->
        Set.Set PackageName ->
        PackageName ->
        PackageName ->
        [[PackageName]]
    step _ _ current neighbour
        | neighbour == goal = [[current, goal]]
    step remaining visited current neighbour =
        let visited' = Set.insert neighbour visited
            subPaths = go remaining visited' neighbour
         in map (current :) subPaths

{- | Count the exact total number of simple paths from @start@ to @goal@,
without any cap. Performs a full DFS traversal so the result is always the
true total count.

WHY_DEPENDS-EDGE-003 / WHY_DEPENDS-SC-008
-}
countPathsExact ::
    Map.Map PackageName (Set.Set PackageName) ->
    PackageName ->
    PackageName ->
    Int
countPathsExact fwdMap start goal =
    go (Set.singleton start) start
  where
    go :: Set.Set PackageName -> PackageName -> Int
    go visited current =
        let neighbours = maybe [] Set.toList (Map.lookup current fwdMap)
            unvisited = filter (`Set.notMember` visited) neighbours
         in foldl' (stepFold visited current) 0 unvisited

    stepFold ::
        Set.Set PackageName ->
        PackageName ->
        Int ->
        PackageName ->
        Int
    stepFold visited current acc neighbour =
        acc + step visited current neighbour

    step ::
        Set.Set PackageName ->
        PackageName ->
        PackageName ->
        Int
    step _ _ neighbour
        | neighbour == goal = 1
    step visited _ neighbour =
        let visited' = Set.insert neighbour visited
         in go visited' neighbour

------------------------------------------------------------------------
-- Tree-collapse adapter (STUB)
------------------------------------------------------------------------

{- | Collapse a non-empty list of annotated dependency paths into a
prefix-compressed tree.

WHY_DEPENDS-FR-002 / WHY_DEPENDS-SC-004: common path prefixes SHALL
appear once in the tree, with branching occurring at the first
diverging node.

STUB: implementation not yet provided; always returns a single
'WhyDependsTerminalLeaf' from the head path's last node.  Tests will
fail on the stub because the tree structure is wrong.
-}
collapseWhyDependsPaths :: NonEmpty WhyDependsPath -> WhyDependsTreeNode
collapseWhyDependsPaths paths =
    -- STUB: return a trivial leaf from the first path's last node.
    WhyDependsTerminalLeaf (NE.last (wdpNodes (NE.head paths))) (wdpAnnotation (NE.head paths))

------------------------------------------------------------------------
-- Delta-path annotation adapter (STUB)
------------------------------------------------------------------------

{- | Annotate each path in the head result relative to the base result.

WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005: when @--delta@ is active,
each path SHALL be annotated 'WhyPathNew' if it appears only in the
head, 'WhyPathRemoved' if only in the base, or 'WhyPathUnchanged' if
in both.

STUB: implementation not yet provided; always annotates every path
'WhyPathUnchanged'.  Tests will fail on the stub because new/removed
paths receive the wrong annotation.
-}
annotateWhyDependsDeltaPaths :: WhyDependsResult -> WhyDependsResult -> [WhyDependsPath]
annotateWhyDependsDeltaPaths _base headResult =
    -- STUB: treat every head path as Unchanged regardless of base.
    [ WhyDependsPath (NE.fromList p) WhyPathUnchanged
    | p <- wdPaths headResult
    , not (null p)
    ]
