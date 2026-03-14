module CabalDepGraph.Graph (
    -- * Graph type
    DepGraph,
    unDepGraph,
    dgModuleCounts,

    -- * Construction
    buildGraph,

    -- * Query
    outgoingDeps,
    moduleCountOf,
) where

import CabalDepGraph.Types (AppError (..), ModuleCount, PackageInfo, PackageName, piDependencies, piModuleCount, piName, piPath)
import Data.Map.Strict (Map)
import qualified Data.Map.Strict as Map
import Data.Set (Set)
import qualified Data.Set as Set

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
data DepGraph = DepGraph
    { unDepGraph :: Map PackageName (Set PackageName)
    -- ^ Adjacency map: each package maps to its internal direct dependencies.
    , dgModuleCounts :: Map PackageName ModuleCount
    -- ^ Module-count index: each package maps to its module count.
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
                     in Map.insert (piName pkg) internalDeps m
                )
                Map.empty
                pkgs
        mcs =
            foldl
                ( \m pkg ->
                    Map.insert (piName pkg) (piModuleCount pkg) m
                )
                Map.empty
                pkgs
    Right (DepGraph adj mcs)
  where
    checkDup ::
        Either AppError (Map PackageName FilePath) ->
        PackageInfo ->
        Either AppError (Map PackageName FilePath)
    checkDup (Left e) _ = Left e
    checkDup (Right m) pkg =
        let name = piName pkg
            path = piPath pkg
         in case Map.lookup name m of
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
outgoingDeps graph pkg = Map.lookup pkg (unDepGraph graph)

{- | Return the module count for the given package, or 'Nothing' if the
package is not a node in the graph.

DEP_WEIGHT-FR-001
-}
moduleCountOf :: DepGraph -> PackageName -> Maybe ModuleCount
moduleCountOf graph pkg = Map.lookup pkg (dgModuleCounts graph)
