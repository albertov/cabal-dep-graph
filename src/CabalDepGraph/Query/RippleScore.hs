module CabalDepGraph.Query.RippleScore (
    -- * Queries
    rippleScore,
    rippleScoreContributors,

    -- * Helpers (exposed for testing)
    sortContributors,
) where

import CabalDepGraph.Graph (DepGraph, moduleCountOf)
import CabalDepGraph.Query.BlastRadius (blastRadius)
import CabalDepGraph.Score.Types (BlastRadiusResult (..), RippleScoreResult, mkRippleScoreResult)
import CabalDepGraph.Types (AppError, ModuleCount, PackageName, mkModuleCount, unModuleCount, unPackageName)
import Data.List (sortBy)
import Data.Maybe (fromMaybe)
import Data.Ord (Down (..))
import qualified Data.Set as Set

{- | Compute the ripple score for a package: the weighted sum of module counts
across all direct and transitive dependents (packages that depend on the
queried package).

The score is the sum of module counts of all packages in the blast radius
(packages that would be affected if this package changes).

Returns @Left (UnknownPackage …)@ when the package is not a node in the
graph.

RIPPLE_SCORE-FR-001 / RIPPLE_SCORE-FR-002 / RIPPLE_SCORE-EDGE-001
-}
rippleScore :: DepGraph -> PackageName -> Either AppError RippleScoreResult
rippleScore graph pkg = do
    contributors <- rippleScoreContributors graph pkg
    Right (mkRippleScoreResult pkg contributors)

{- | Compute the per-package module-count breakdown for all direct and
transitive dependents (blast radius) of the given package.

Returns @Left (UnknownPackage …)@ when the package is not a node in the
graph.

RIPPLE_SCORE-FR-001 / RIPPLE_SCORE-SC-001 / RIPPLE_SCORE-SC-002
-}
rippleScoreContributors ::
    DepGraph ->
    PackageName ->
    Either AppError [(PackageName, ModuleCount)]
rippleScoreContributors graph pkg = do
    br <- blastRadius graph pkg
    let dependents = Set.toList (brPackages br)
        withCounts =
            map
                (\p -> (p, fromMaybe (mkModuleCount 0) (moduleCountOf graph p)))
                dependents
    Right (sortContributors withCounts)

{- | Sort a contributors list: primary key is module count descending, secondary
key is package name ascending (deterministic tie-breaking).

RIPPLE_SCORE-FR-002 (deterministic ordering)
-}
sortContributors :: [(PackageName, ModuleCount)] -> [(PackageName, ModuleCount)]
sortContributors =
    sortBy $ \(na, ma) (nb, mb) ->
        compare (Down (unModuleCount ma)) (Down (unModuleCount mb))
            <> compare (unPackageName na) (unPackageName nb)
