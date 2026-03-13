module CabalDepGraph.Graph
    ( -- * Graph type
      DepGraph
    , unDepGraph

      -- * Construction
    , buildGraph

      -- * Query
    , outgoingDeps
    ) where

import CabalDepGraph.Types (AppError (..), PackageInfo, PackageName, piDependencies, piName, piPath)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set (Set)
import Data.Set qualified as Set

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
  * Returns @Left (DuplicatePackage …)@ on duplicate package names.

GRAPH_CONSTRUCTION-FR-005 / SC-011 / SC-012
-}
buildGraph :: [PackageInfo] -> Either AppError DepGraph
buildGraph pkgs = do
    -- Detect duplicates while building a name → path index
    nameIndex <- foldl checkDup (Right Map.empty) pkgs
    let internalNames = Map.keysSet nameIndex
    -- Build adjacency map: for each package, filter deps to internal names only
    let adj =
            foldl
                ( \m pkg ->
                    let internalDeps = Set.intersection (piDependencies pkg) internalNames
                    in  Map.insert (piName pkg) internalDeps m
                )
                Map.empty
                pkgs
    Right (DepGraph adj)
  where
    checkDup
        :: Either AppError (Map PackageName FilePath)
        -> PackageInfo
        -> Either AppError (Map PackageName FilePath)
    checkDup (Left e) _ = Left e
    checkDup (Right m) pkg =
        let name = piName pkg
            path = piPath pkg
        in  case Map.lookup name m of
                Just existingPath ->
                    Left (DuplicatePackage name existingPath path)
                Nothing ->
                    Right (Map.insert name path m)

------------------------------------------------------------------------
-- Query
------------------------------------------------------------------------

{- | Return the set of internal packages that @pkg@ directly depends on
in the graph.  Returns 'Nothing' when @pkg@ is not a node in the graph.

GRAPH_CONSTRUCTION-FR-005 / SC-011 / SC-012
-}
outgoingDeps :: DepGraph -> PackageName -> Maybe (Set PackageName)
outgoingDeps (DepGraph m) pkg = Map.lookup pkg m
