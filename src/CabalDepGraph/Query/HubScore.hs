module CabalDepGraph.Query.HubScore (
    -- * Query
    hubScore,
    hubScores,
) where

import CabalDepGraph.Graph (DepGraph, unDepGraph)
import CabalDepGraph.Score.Types (HubScoreResult (..), mkHubScoreResult)
import CabalDepGraph.Types (AppError (..), PackageName, unPackageName)
import Data.List (sortBy)
import qualified Data.Map.Strict as Map
import Data.Ord (Down (..))

{- | Compute the hub score for a single package.

Fan-in  = number of packages that directly depend on @pkg@.
Fan-out = number of internal packages that @pkg@ directly depends on.
Score   = fan-in × fan-out.

Returns @Left (UnknownPackage …)@ when the package is not a node in the graph.

HUB_SCORE-FR-001 / FR-002
-}
hubScore :: DepGraph -> PackageName -> Either AppError HubScoreResult
hubScore graph pkg =
    let fwdMap = unDepGraph graph
     in if Map.member pkg fwdMap
            then -- RED stub: always returns 0/0 — real implementation pending
                Right (mkHubScoreResult pkg 0 0)
            else
                let suggestions =
                        sortBy
                            (\a b -> compare (unPackageName a) (unPackageName b))
                            (Map.keys fwdMap)
                 in Left (UnknownPackage pkg suggestions)

{- | Compute hub scores for all packages in the graph, sorted by score
descending (ties broken arbitrarily).

HUB_SCORE-FR-003
-}
hubScores :: DepGraph -> [HubScoreResult]
hubScores graph =
    let fwdMap = unDepGraph graph
        stubs = map (\pkg -> mkHubScoreResult pkg 0 0) (Map.keys fwdMap)
     in sortBy (\a b -> compare (Down (hsScore a)) (Down (hsScore b))) stubs
