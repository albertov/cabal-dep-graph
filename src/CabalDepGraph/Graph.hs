module CabalDepGraph.Graph
    ( -- * Graph type
      DepGraph
    , unDepGraph

      -- * Construction
    , buildGraph

      -- * Query
    , outgoingDeps
    ) where

import CabalDepGraph.Types (AppError, PackageInfo, PackageName)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set (Set)

------------------------------------------------------------------------
-- Graph type
------------------------------------------------------------------------

{- | Dependency graph for a mono-repo.  Adjacency map keyed by 'PackageName';
each value is the set of internal (mono-repo) packages that the key directly
depends on.

Packages with no internal dependencies appear as keys with an empty set.
External (non-mono-repo) packages are NOT included as keys or values.

GRAPH_CONSTRUCTION-FR-005 / SC-011 / SC-012
-}
newtype DepGraph = DepGraph
    { unDepGraph :: Map PackageName (Set PackageName)
    }
    deriving (Show, Eq)

------------------------------------------------------------------------
-- Construction
------------------------------------------------------------------------

{- | Build a 'DepGraph' from a list of 'PackageInfo' values.

Rules:
  * Every package in the input list becomes a node (key) in the graph.
  * An edge A → B is included iff B is also present in the input list.
    (GRAPH_CONSTRUCTION-FR-005 / SC-011 / SC-012)
  * Packages with no internal deps appear as isolated nodes with empty
    adjacency sets.
  * Returns @Left (UnknownPackage …)@ on duplicate package names.

RED stub: always returns an empty graph regardless of input.
-}
buildGraph :: [PackageInfo] -> Either AppError DepGraph
buildGraph _pkgs = Right (DepGraph Map.empty)

------------------------------------------------------------------------
-- Query
------------------------------------------------------------------------

{- | Return the set of internal packages that @pkg@ directly depends on
in the graph.  Returns 'Nothing' when @pkg@ is not a node in the graph.

GRAPH_CONSTRUCTION-FR-005 / SC-011 / SC-012
-}
outgoingDeps :: DepGraph -> PackageName -> Maybe (Set PackageName)
outgoingDeps (DepGraph m) pkg = Map.lookup pkg m
