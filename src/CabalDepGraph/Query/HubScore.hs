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
import qualified Data.Set as Set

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
            then
                let fanOut = Set.size (fwdMap Map.! pkg)
                    fanIn = Map.size (Map.filter (Set.member pkg) fwdMap)
                 in Right (mkHubScoreResult pkg fanIn fanOut)
            else
                let suggestions =
                        sortBy
                            (\a b -> compare (unPackageName a) (unPackageName b))
                            (Map.keys fwdMap)
                 in Left (UnknownPackage pkg suggestions)

{- | Compute hub scores for all packages in the graph, sorted by score
descending (ties broken by package name ascending).

HUB_SCORE-FR-003
-}
hubScores :: DepGraph -> [HubScoreResult]
hubScores graph =
    let fwdMap = unDepGraph graph
        results =
            map
                ( \pkg ->
                    let fanOut = Set.size (fwdMap Map.! pkg)
                        fanIn = Map.size (Map.filter (Set.member pkg) fwdMap)
                     in mkHubScoreResult pkg fanIn fanOut
                )
                (Map.keys fwdMap)
     in sortBy
            ( \a b ->
                compare (Down (hsScore a)) (Down (hsScore b))
                    <> compare (unPackageName (hsPackage a)) (unPackageName (hsPackage b))
            )
            results
