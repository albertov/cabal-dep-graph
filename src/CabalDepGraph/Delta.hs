module CabalDepGraph.Delta (
    -- * Types
    Edge,

    -- * Functions
    edgeAnnotations,
    metricDeltaFor,
) where

import CabalDepGraph.Graph (DepGraph)
import CabalDepGraph.Types (AppError, Delta (..), DeltaAnnotation (..), PackageName)
import Data.Map.Strict (Map)

{- | A directed edge between two packages: @(dependent, dependency)@.

An edge @(a, b)@ means package @a@ directly depends on package @b@ in
the internal graph.

DELTA_MODE-SC-007 / DELTA_MODE-SC-008
-}
type Edge = (PackageName, PackageName)

{- | Compute delta annotations for all edges that appear in either graph.

  * 'New'       — edge exists in the head graph but not the base graph
  * 'Removed'   — edge exists in the base graph but not the head graph
  * 'Unchanged' — edge exists in both the base and head graphs

Only internal edges (those tracked in the adjacency map) are considered.

DELTA_MODE-SC-007 / DELTA_MODE-SC-008
-}
edgeAnnotations :: DepGraph -> DepGraph -> Map Edge DeltaAnnotation
edgeAnnotations = error "edgeAnnotations: not implemented"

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
-}
metricDeltaFor ::
    PackageName ->
    (DepGraph -> PackageName -> Either AppError Int) ->
    DepGraph ->
    DepGraph ->
    Either AppError (Delta Int, Int, DeltaAnnotation)
metricDeltaFor = error "metricDeltaFor: not implemented"
