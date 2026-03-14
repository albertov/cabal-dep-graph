module CabalDepGraph.Query.DepWeight (
    -- * Queries
    depWeight,
    depWeightBreakdown,

    -- * Helpers (exposed for testing)
    closureFrom,
    sortBreakdown,
) where

import CabalDepGraph.Graph (DepGraph)
import CabalDepGraph.Score.Types (DepWeightResult)
import CabalDepGraph.Types (AppError (..), ModuleCount, PackageName)
import Data.Map.Strict (Map)
import Data.Set (Set)

{- | Compute the dependency weight of a package: the sum of module counts for
the package itself plus all transitive internal dependencies, together with a
breakdown and dependency count.

Self is always included in the closure (DEP_WEIGHT-FR-001 / SC-001).

Returns @Left (UnknownPackage …)@ when the package is not a node in the
graph.

DEP_WEIGHT-FR-001 / DEP_WEIGHT-FR-002 / DEP_WEIGHT-EDGE-002
-}
depWeight :: DepGraph -> PackageName -> Either AppError DepWeightResult
depWeight _graph _pkg = error "depWeight: not implemented"

{- | Compute the per-package module-count breakdown for the dependency closure
of the given package (including self).

Returns @Left (UnknownPackage …)@ when the package is not a node in the
graph.

DEP_WEIGHT-FR-001 / DEP_WEIGHT-FR-002
-}
depWeightBreakdown :: DepGraph -> PackageName -> Either AppError [(PackageName, ModuleCount)]
depWeightBreakdown _graph _pkg = error "depWeightBreakdown: not implemented"

{- | Compute the full transitive closure of @start@ in the given adjacency map,
including @start@ itself.

DEP_WEIGHT-FR-001 / SC-001 (self-inclusion)
-}
closureFrom :: Map PackageName (Set PackageName) -> PackageName -> Set PackageName
closureFrom _adjMap _start = error "closureFrom: not implemented"

{- | Sort a breakdown list: primary key is module count descending, secondary
key is package name ascending (deterministic tie-breaking).

DEP_WEIGHT-FR-002 (deterministic ordering)
-}
sortBreakdown :: [(PackageName, ModuleCount)] -> [(PackageName, ModuleCount)]
sortBreakdown _xs = error "sortBreakdown: not implemented"
