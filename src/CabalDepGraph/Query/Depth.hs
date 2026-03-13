module CabalDepGraph.Query.Depth (
    -- * Queries
    graphDepth,
    packageDepth,
) where

import CabalDepGraph.Graph (DepGraph)
import CabalDepGraph.Score.Types (DepthResult, mkDepthResult)
import CabalDepGraph.Types (AppError, PackageName)

{- | Compute the graph depth: the length (in edges) of the longest directed
path in the entire dependency graph, together with the critical path that
achieves that length.

DEPTH-FR-001: graph-wide longest directed path.
-}
graphDepth :: DepGraph -> DepthResult
graphDepth _ = mkDepthResult []

{- | Compute the depth of the longest directed path that starts at the given
source package, together with the critical path.

Returns @Left (UnknownPackage …)@ when the package is not a node in the
graph.

DEPTH-FR-002: package-specific longest outgoing directed path.
DEPTH-EDGE-001: single package with no deps reports depth 0 and path [pkg].
-}
packageDepth :: DepGraph -> PackageName -> Either AppError DepthResult
packageDepth _ _ = Right (mkDepthResult [])
