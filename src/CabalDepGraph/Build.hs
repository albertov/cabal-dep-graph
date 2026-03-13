{- | Pipeline: git revision → parse → DepGraph.

GRAPH_CONSTRUCTION-FR-001: discover .cabal files via git list and .cabal filter.
GRAPH_CONSTRUCTION-FR-002: read each discovered cabal via git show rev:path.
GRAPH_CONSTRUCTION-SC-004: discovered at HEAD → retrieve via git show HEAD:path.
GRAPH_CONSTRUCTION-SC-005: discovered at rev abc123 → retrieve via git show abc123:path.
-}
module CabalDepGraph.Build (
    -- * Result type
    GraphBuildResult (..),

    -- * Pipeline
    buildGraphAtRev,
) where

import CabalDepGraph.Git (GitOps)
import CabalDepGraph.Graph (DepGraph, buildGraph)
import CabalDepGraph.Types (AppError, Rev)
import Prelude hiding (readFile)

------------------------------------------------------------------------
-- Result type
------------------------------------------------------------------------

{- | Successful result of the build-graph pipeline.

Contains the constructed dependency graph and the list of .cabal paths
that were discovered and parsed at the requested revision.

GRAPH_CONSTRUCTION-FR-001 / GRAPH_CONSTRUCTION-FR-002
-}
data GraphBuildResult = GraphBuildResult
    { gbrGraph :: !DepGraph
    -- ^ The constructed dependency graph.
    , gbrCabalPaths :: ![FilePath]
    -- ^ The .cabal paths discovered at the given revision.
    }
    deriving (Show, Eq)

------------------------------------------------------------------------
-- Pipeline
------------------------------------------------------------------------

{- | Run the full pipeline: list .cabal files at the given revision,
read each one, parse it, and build a dependency graph.

The @e@ type parameter is the error type produced by the underlying
git operations (e.g. @GitMockError@ in tests, @Text@ in production).

Returns @Left AppError@ on the first failure encountered:
  * @CabalParseError path msg@ when a .cabal file fails to parse.
  * @DuplicatePackage name p1 p2@ when two packages share a name.

GRAPH_CONSTRUCTION-FR-001 / GRAPH_CONSTRUCTION-FR-002
GRAPH_CONSTRUCTION-SC-004 / GRAPH_CONSTRUCTION-SC-005
-}
buildGraphAtRev ::
    GitOps (Either e) ->
    Rev ->
    Either AppError GraphBuildResult
buildGraphAtRev _ops _rev =
    -- STUB: intentionally wrong — always returns an empty graph so
    -- that RED tests fail on missing edges and missing parse errors.
    Right (GraphBuildResult (either (error "impossible") id (buildGraph [])) [])
