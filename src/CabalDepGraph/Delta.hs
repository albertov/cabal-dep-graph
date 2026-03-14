module CabalDepGraph.Delta (
    -- * Types
    Edge,

    -- * Functions
    packageAnnotations,
    edgeAnnotations,
    metricDeltaFor,
    resolveDeltaRange,
) where

import CabalDepGraph.Git (GitOps (..))
import CabalDepGraph.Graph (DepGraph, unDepGraph)
import CabalDepGraph.Types (AppError (..), Delta (..), DeltaAnnotation (..), DeltaRange (..), PackageName, Rev, mkRev)
import Data.Map.Strict (Map)
import qualified Data.Map.Strict as Map
import Data.Set (Set)
import qualified Data.Set as Set

{- | A directed edge between two packages: @(dependent, dependency)@.

An edge @(a, b)@ means package @a@ directly depends on package @b@ in
the internal graph.
-}
type Edge = (PackageName, PackageName)

{- | Compute delta annotations for all packages that appear in either graph.

  * 'New'       — package exists in the head graph but not the base graph
                  (DELTA_MODE-SC-007)
  * 'Removed'   — package exists in the base graph but not the head graph
                  (DELTA_MODE-SC-008)
  * 'Unchanged' — package exists in both the base and head graphs

DELTA_MODE-SC-007 / DELTA_MODE-SC-008
DELTA_MODE-FR-005: Provides core diff capability for package-level annotations
-}
packageAnnotations :: DepGraph -> DepGraph -> Map PackageName DeltaAnnotation
packageAnnotations base hd =
    let basePkgs = Map.keysSet (unDepGraph base)
        headPkgs = Map.keysSet (unDepGraph hd)
        allPkgs = Set.union basePkgs headPkgs
        annotate p
            | Set.member p basePkgs && Set.member p headPkgs = Unchanged
            | Set.member p headPkgs = New
            | otherwise = Removed
     in Set.foldl' (\m p -> Map.insert p (annotate p) m) Map.empty allPkgs

-- | Extract the complete set of directed edges from a 'DepGraph'.
graphEdges :: DepGraph -> Set Edge
graphEdges g =
    Map.foldlWithKey'
        ( \acc pkg deps ->
            Set.foldl' (\s dep -> Set.insert (pkg, dep) s) acc deps
        )
        Set.empty
        (unDepGraph g)

{- | Compute delta annotations for all edges that appear in either graph.

  * 'New'       — edge exists in the head graph but not the base graph
  * 'Removed'   — edge exists in the base graph but not the head graph
  * 'Unchanged' — edge exists in both the base and head graphs

Only internal edges (those tracked in the adjacency map) are considered.

DELTA_MODE-FR-005: Provides core diff capability for edge-level annotations
-}
edgeAnnotations :: DepGraph -> DepGraph -> Map Edge DeltaAnnotation
edgeAnnotations base hd =
    let baseEdges = graphEdges base
        headEdges = graphEdges hd
        allEdges = Set.union baseEdges headEdges
        annotate e
            | Set.member e baseEdges && Set.member e headEdges = Unchanged
            | Set.member e headEdges = New
            | otherwise = Removed
     in Set.foldl' (\m e -> Map.insert e (annotate e) m) Map.empty allEdges

{- | Compute a metric delta for a single package between two graph revisions.

Applies @metric@ to the package in each of the two graphs and returns:

@Right (Delta baseVal headVal, headVal - baseVal, annotation)@

where:
  * @Delta baseVal headVal@ — metric values at base and head revisions
  * @headVal - baseVal@     — signed change (positive = increase)
  * 'Changed'               — annotation when @baseVal ≠ headVal@
  * 'Unchanged'             — annotation when @baseVal == headVal@

Returns @Left err@ when the metric function fails on either graph revision
(e.g. 'UnknownPackage' if the package does not exist in that revision).

DELTA_MODE-SC-009
DELTA_MODE-FR-005: Computes metric deltas for package-level diff analysis
-}
metricDeltaFor ::
    PackageName ->
    (DepGraph -> PackageName -> Either AppError Int) ->
    DepGraph ->
    DepGraph ->
    Either AppError (Delta Int, Int, DeltaAnnotation)
metricDeltaFor pkg metric base hd = do
    baseVal <- metric base pkg
    headVal <- metric hd pkg
    let ann = if baseVal == headVal then Unchanged else Changed
    Right (Delta{deltaBase = baseVal, deltaHead = headVal}, headVal - baseVal, ann)

{- | Resolve a 'DeltaRange' to a concrete @(base, head)@ revision pair.

Behaviour by constructor:

  * 'DefaultDelta'      — calls @mergeBase "main" "HEAD"@ and returns
                          @(mergeBaseResult, "HEAD")@.
                          Falls back to @"master"@ when @"main"@ fails.
  * 'ExplicitBase' b    — calls @mergeBase b "HEAD"@ and returns
                          @(mergeBaseResult, "HEAD")@.
  * 'ExplicitRange' b h — returns @(b, h)@ directly, bypassing
                          'mergeBase' entirely.

DELTA_MODE-SC-005 / DELTA_MODE-SC-006
DELTA_MODE-FR-006: Resolves the delta range to concrete git revisions
-}
resolveDeltaRange ::
    GitOps (Either e) ->
    DeltaRange ->
    Either AppError (Rev, Rev)
resolveDeltaRange ops DefaultDelta =
    case mergeBase ops (mkRev "main") (mkRev "HEAD") of
        Right base -> Right (base, mkRev "HEAD")
        Left _ ->
            case mergeBase ops (mkRev "master") (mkRev "HEAD") of
                Right base -> Right (base, mkRev "HEAD")
                Left _ -> Left NoBaseBranch
resolveDeltaRange _ops (ExplicitBase rev) =
    Right (rev, mkRev "HEAD")
resolveDeltaRange _ops (ExplicitRange base hd) =
    Right (base, hd)
