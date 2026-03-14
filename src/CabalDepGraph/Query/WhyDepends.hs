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
import Data.Maybe (fromMaybe, mapMaybe)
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
without any cap. Applies relevance pruning (nodes reachable from @start@ that
can reach @goal@), then uses dynamic-programming on the DAG if the relevant
subgraph is acyclic, or falls back to simple-path DFS with visited-set
semantics when cycles are present. Counts internally in @Integer@ and
saturates to @Int@ at the boundary to avoid overflow.

WHY_DEPENDS-EDGE-003 / WHY_DEPENDS-SC-008
-}
countPathsExact ::
    Map.Map PackageName (Set.Set PackageName) ->
    PackageName ->
    PackageName ->
    Int
countPathsExact fwdMap start goal =
    -- Saturate Integer count to Int
    saturate (countInteger fwdMap start goal)
  where
    saturate :: Integer -> Int
    saturate n
        | n >= fromIntegral (maxBound :: Int) = maxBound
        | otherwise = fromIntegral n

countInteger ::
    Map.Map PackageName (Set.Set PackageName) ->
    PackageName ->
    PackageName ->
    Integer
countInteger fwdMap start goal =
    let
        -- Step 1: relevance pruning
        reachableFromStart = reachableSet fwdMap start
        -- Build reverse graph restricted to reachable-from-start nodes
        revMap = buildReverse fwdMap reachableFromStart
        canReachGoal = reachableSet revMap goal
        -- Relevant subgraph: nodes reachable from start AND can reach goal
        relevant = Set.intersection reachableFromStart canReachGoal
        -- Restrict fwdMap to relevant nodes only
        subMap =
            Map.mapWithKey
                (\_ vs -> Set.filter (`Set.member` relevant) vs)
                (Map.filterWithKey (\k _ -> Set.member k relevant) fwdMap)
     in
        if Set.null relevant
            then 0
            else case topoOrder subMap relevant of
                Just order ->
                    -- Acyclic: DP in reverse topological order
                    dpCount subMap order start goal
                Nothing ->
                    -- Cyclic: fall back to simple-path DFS
                    dfsCount subMap start goal

-- | BFS/DFS reachability from a source in fwdMap (deterministic).
reachableSet ::
    Map.Map PackageName (Set.Set PackageName) ->
    PackageName ->
    Set.Set PackageName
reachableSet fwdMap src = go (Set.singleton src) [src]
  where
    go visited [] = visited
    go visited (n : queue) =
        let nbrs = Set.toAscList (fromMaybe Set.empty (Map.lookup n fwdMap))
            newNbrs = filter (`Set.notMember` visited) nbrs
            visited' = foldl' (flip Set.insert) visited newNbrs
         in go visited' (queue <> newNbrs)

-- | Build a reverse adjacency map restricted to a node set.
buildReverse ::
    Map.Map PackageName (Set.Set PackageName) ->
    Set.Set PackageName ->
    Map.Map PackageName (Set.Set PackageName)
buildReverse fwdMap nodes =
    foldl' addEdges Map.empty (Set.toList nodes)
  where
    addEdges revMap src =
        let succs = Set.toList (fromMaybe Set.empty (Map.lookup src fwdMap))
            relevantSuccs = filter (`Set.member` nodes) succs
         in foldl' (\m dst -> Map.insertWith Set.union dst (Set.singleton src) m) revMap relevantSuccs

{- | Attempt a topological sort (Kahn's algorithm) of the subgraph.
Returns @Just order@ if acyclic, @Nothing@ if a cycle is detected.
Order is deterministic (lexicographic tie-break via Set.toAscList).
-}
topoOrder ::
    Map.Map PackageName (Set.Set PackageName) ->
    Set.Set PackageName ->
    Maybe [PackageName]
topoOrder subMap nodes =
    let
        -- Compute in-degree for each node in the subgraph
        inDeg =
            foldl'
                ( \acc n ->
                    let succs = fromMaybe Set.empty (Map.lookup n subMap)
                     in Set.foldl'
                            (\a s -> Map.insertWith (+) s (1 :: Int) a)
                            acc
                            succs
                )
                (Map.fromSet (const 0) nodes)
                nodes
        -- Initial queue: zero in-degree nodes, sorted for determinism
        zeroIn = Set.fromList [n | (n, d) <- Map.toAscList inDeg, d == 0]
     in
        kahn (Set.size nodes) inDeg zeroIn []
  where
    kahn total _ queue acc
        | Set.null queue =
            -- Cycle detected if not all relevant nodes were processed
            if length acc == total then Just (reverse acc) else Nothing
    kahn total inDeg queue acc =
        -- Pick smallest node for determinism
        let (n, queue') = Set.deleteFindMin queue
            succs = Set.toAscList (fromMaybe Set.empty (Map.lookup n subMap))
            (inDeg', queue'') =
                foldl'
                    ( \(deg, q) s ->
                        let d' = fromMaybe 0 (Map.lookup s deg) - 1
                            deg' = Map.insert s d' deg
                            q' = if d' == 0 then Set.insert s q else q
                         in (deg', q')
                    )
                    (inDeg, queue')
                    succs
            acc' = n : acc
         in kahn total inDeg' queue'' acc'

{- | Dynamic-programming path count on a DAG. Processes nodes in topological
order; @dp[n]@ = number of simple paths from @n@ to @goal@ in subgraph.
-}
dpCount ::
    Map.Map PackageName (Set.Set PackageName) ->
    [PackageName] ->
    PackageName ->
    PackageName ->
    Integer
dpCount subMap order start goal =
    -- Process in reverse topological order to fill dp bottom-up
    let revOrder = reverse order
        dp0 = Map.fromSet (const (0 :: Integer)) (Set.fromList order)
        -- goal contributes 1 to itself (base case)
        dpInit = Map.insert goal 1 dp0
        dpFinal =
            foldl'
                ( \dp n ->
                    if n == goal
                        then dp -- base case already set
                        else
                            let succs = Set.toAscList (fromMaybe Set.empty (Map.lookup n subMap))
                                total = foldl' (\acc s -> acc + fromMaybe 0 (Map.lookup s dp)) 0 succs
                             in Map.insert n total dp
                )
                dpInit
                revOrder
     in fromMaybe 0 (Map.lookup start dpFinal)

-- | Simple-path DFS count (fallback for cyclic subgraphs).
dfsCount ::
    Map.Map PackageName (Set.Set PackageName) ->
    PackageName ->
    PackageName ->
    Integer
dfsCount subMap start goal =
    go (Set.singleton start) start
  where
    go :: Set.Set PackageName -> PackageName -> Integer
    go visited current =
        let neighbours = Set.toAscList (fromMaybe Set.empty (Map.lookup current subMap))
            unvisited = filter (`Set.notMember` visited) neighbours
         in foldl' (stepFold visited) 0 unvisited

    stepFold :: Set.Set PackageName -> Integer -> PackageName -> Integer
    stepFold visited acc neighbour = acc + step visited neighbour

    step :: Set.Set PackageName -> PackageName -> Integer
    step _ neighbour | neighbour == goal = 1
    step visited neighbour =
        go (Set.insert neighbour visited) neighbour

------------------------------------------------------------------------
-- Trie (internal helper for tree-collapse)
------------------------------------------------------------------------

{- | Internal trie node used during prefix-collapse construction.

Each node stores an optional annotation (present when a path ends
at this node) and a map of children keyed by PackageName.
-}
data Trie = Trie
    { trieTerminal :: !(Maybe WhyPathAnnotation)
    , trieChildren :: !(Map.Map PackageName Trie)
    }

-- | Empty trie node: no terminal, no children.
emptyTrie :: Trie
emptyTrie = Trie Nothing Map.empty

{- | Insert a single annotated path into a trie.
The path is a list of PackageName; the annotation marks the endpoint.
-}
insertPath :: [PackageName] -> WhyPathAnnotation -> Trie -> Trie
insertPath [] ann trie = trie{trieTerminal = Just ann}
insertPath (x : xs) ann trie =
    let child = Map.findWithDefault emptyTrie x (trieChildren trie)
        child' = insertPath xs ann child
     in trie{trieChildren = Map.insert x child' (trieChildren trie)}

{- | Convert a trie node rooted at @pkg@ into a 'WhyDependsTreeNode'.

Constructor selection follows the spec:
  - terminal + no children  → 'WhyDependsTerminalLeaf'
  - terminal + has children → 'WhyDependsTerminalBranch'
  - no terminal + has children → 'WhyDependsInternal'

Children are sorted deterministically by package name.

WHY_DEPENDS-FR-002 / WHY_DEPENDS-SC-004
-}
trieToNode :: PackageName -> Trie -> Maybe WhyDependsTreeNode
trieToNode pkg trie =
    let childPairs =
            sortBy
                (\(a, _) (b, _) -> compare (unPackageName a) (unPackageName b))
                (Map.toList (trieChildren trie))
        childNodes = mapMaybe (uncurry trieToNode) childPairs
     in case (trieTerminal trie, NE.nonEmpty childNodes) of
            (Just ann, Nothing) ->
                Just (WhyDependsTerminalLeaf pkg ann)
            (Just ann, Just cs) ->
                Just (WhyDependsTerminalBranch pkg ann cs)
            (Nothing, Just cs) ->
                Just (WhyDependsInternal pkg cs)
            (Nothing, Nothing) ->
                -- Orphan node with no terminal and no children: skip.
                Nothing

------------------------------------------------------------------------
-- Tree-collapse adapter
------------------------------------------------------------------------

{- | Collapse a non-empty list of annotated dependency paths into a
prefix-compressed tree.

WHY_DEPENDS-FR-002 / WHY_DEPENDS-SC-004: common path prefixes SHALL
appear once in the tree, with branching occurring at the first
diverging node.

Algorithm:
  1. Build a trie by inserting every non-empty path's nodes.
  2. The trie root is a virtual sentinel; its single child is the
     true root of the result tree.
  3. Convert the trie to 'WhyDependsTreeNode' with constructor
     selection based on terminal/children presence.

Total function: no @head@, @fromJust@, or @error@ for normal flow.
Children are sorted by package name for determinism.
-}
collapseWhyDependsPaths :: NonEmpty WhyDependsPath -> WhyDependsTreeNode
collapseWhyDependsPaths paths =
    let
        -- Build a sentinel root trie encompassing all paths.
        sentinelTrie =
            foldl'
                ( \trie wp ->
                    let nodes = NE.toList (wdpNodes wp)
                     in insertPath nodes (wdpAnnotation wp) trie
                )
                emptyTrie
                (NE.toList paths)
        -- The sentinel's children are the actual top-level nodes.
        -- Sort children deterministically.
        topPairs =
            sortBy
                (\(a, _) (b, _) -> compare (unPackageName a) (unPackageName b))
                (Map.toList (trieChildren sentinelTrie))
        topNodes = mapMaybe (uncurry trieToNode) topPairs
     in
        case NE.nonEmpty topNodes of
            Just (root NE.:| _) -> root
            -- Fallback: at least one path exists; return leaf from first path's last node.
            -- This branch is unreachable given NonEmpty input with non-empty paths.
            Nothing ->
                WhyDependsTerminalLeaf
                    (NE.last (wdpNodes (NE.head paths)))
                    (wdpAnnotation (NE.head paths))

------------------------------------------------------------------------
-- Delta-path annotation adapter
------------------------------------------------------------------------

{- | Annotate each path in the union of base and head results.

WHY_DEPENDS-FR-003 / WHY_DEPENDS-SC-005: when @--delta@ is active,
each path SHALL be annotated 'WhyPathNew' if it appears only in the
head, 'WhyPathRemoved' if only in the base, or 'WhyPathUnchanged' if
in both.

Algorithm:
  - Collect the set of non-empty paths from base and head.
  - For each path in the union (base ∪ head):
      * in both  → 'WhyPathUnchanged'
      * head only → 'WhyPathNew'
      * base only → 'WhyPathRemoved'
  - Order: paths that appear in both, then head-only, then base-only,
    each group sorted lexicographically for determinism.
-}
annotateWhyDependsDeltaPaths :: WhyDependsResult -> WhyDependsResult -> [WhyDependsPath]
annotateWhyDependsDeltaPaths baseResult headResult =
    let basePaths = Set.fromList (filter (not . null) (wdPaths baseResult))
        headPaths = Set.fromList (filter (not . null) (wdPaths headResult))
        allPaths = Set.union basePaths headPaths
        annotate p
            | Set.member p basePaths && Set.member p headPaths = WhyPathUnchanged
            | Set.member p headPaths = WhyPathNew
            | otherwise = WhyPathRemoved
        mkWDP p =
            case NE.nonEmpty p of
                Just ne -> Just (WhyDependsPath ne (annotate p))
                Nothing -> Nothing
     in mapMaybe mkWDP (Set.toAscList allPaths)
