module CabalDepGraph.Query.WhyDepends (
    -- * Query
    whyDepends,
) where

import CabalDepGraph.Graph (DepGraph, unDepGraph)
import CabalDepGraph.Score.Types (WhyDependsResult, mkWhyDependsResult)
import CabalDepGraph.Types (AppError (..), PackageName, unPackageName)
import Data.List (sortBy)
import qualified Data.Map.Strict as Map

{- | Find all dependency paths from @source@ to @target@ in the graph.

Returns @Left (UnknownPackage …)@ when either @source@ or @target@
is not a node in the graph.

When @source == target@, returns a single trivial path @[[source]]@.

WHY_DEPENDS-FR-001 / WHY_DEPENDS-SC-001 / WHY_DEPENDS-SC-002 /
WHY_DEPENDS-SC-003 / WHY_DEPENDS-EDGE-001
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
                    else -- STUB: intentionally wrong — returns empty paths for all cases
                    -- so RED tests fail on path-list assertions.
                        Right (mkWhyDependsResult src tgt [] False)
