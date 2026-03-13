module CabalDepGraph.Query.BlastRadius (
    -- * Query
    blastRadius,
) where

import CabalDepGraph.Graph (DepGraph, unDepGraph)
import CabalDepGraph.Score.Types (BlastRadiusResult, mkBlastRadiusResult)
import CabalDepGraph.Types (AppError (..), PackageName, unPackageName)
import Data.List (sortBy)
import Data.Map.Strict (Map)
import qualified Data.Map.Strict as Map
import Data.Set (Set)
import qualified Data.Set as Set

{- | Compute the blast radius of a package: the set of all packages
(direct and transitive) that depend on the queried package.

The queried package itself is excluded from the result set.

Returns @Left (UnknownPackage …)@ when the package is not a node in the
graph.

BLAST_RADIUS-FR-001 / BLAST_RADIUS-FR-002 / BLAST_RADIUS-EDGE-003
-}
blastRadius :: DepGraph -> PackageName -> Either AppError BlastRadiusResult
blastRadius graph pkg =
    let fwdMap = unDepGraph graph
     in if Map.member pkg fwdMap
            then
                let revMap = buildReverseMap fwdMap
                    dependents = reachableFrom revMap pkg
                    result = Set.delete pkg dependents
                 in Right (mkBlastRadiusResult pkg result)
            else
                -- BLAST_RADIUS-EDGE-003: unknown package → Left UnknownPackage with suggestions
                let suggestions =
                        sortBy
                            (\a b -> compare (unPackageName a) (unPackageName b))
                            (Map.keys fwdMap)
                 in Left (UnknownPackage pkg suggestions)

{- | Build reverse adjacency map from forward adjacency map.
For each edge A → B in the forward map, add B → A in the reverse map.
-}
buildReverseMap ::
    Map PackageName (Set PackageName) ->
    Map PackageName (Set PackageName)
buildReverseMap fwdMap =
    Map.foldlWithKey' addEdges initMap fwdMap
  where
    -- Start with all keys mapped to empty sets (isolated nodes included)
    initMap = Map.map (const Set.empty) fwdMap

    addEdges revMap src =
        Set.foldl' (\m dep -> Map.insertWith Set.union dep (Set.singleton src) m) revMap

{- | Collect all nodes reachable from @start@ in the given adjacency map
using BFS, including @start@ itself.
-}
reachableFrom :: Map PackageName (Set PackageName) -> PackageName -> Set PackageName
reachableFrom adjMap start = go Set.empty [start]
  where
    go visited [] = visited
    go visited (x : xs)
        | Set.member x visited = go visited xs
        | otherwise =
            let visited' = Set.insert x visited
                neighbours = maybe [] Set.toList (Map.lookup x adjMap)
             in go visited' (neighbours <> xs)
