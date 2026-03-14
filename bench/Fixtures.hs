-- | Deterministic synthetic DAG fixtures for benchmarking.
--
-- Generates chain + fan-out DAGs of configurable sizes.  The topology
-- is intentionally varied so each query exercises a realistic code path:
--
--   * A linear chain ensures non-trivial depth and blast-radius answers.
--   * Fan-out from a root ensures non-trivial hub-score answers.
--   * Module counts grow linearly with index so dep-weight sums are
--     non-degenerate.
--
-- All fixtures are @Right@-biased: 'buildGraph' is called with a
-- well-formed input list and any @Left@ is turned into an 'error' with
-- a descriptive message (acceptable at fixture-build time, not in
-- query adapters).
module Fixtures (
    -- * Fixture sizes
    SyntheticGraph (..),
    mkSyntheticGraph,

    -- * Sizes
    graph64,
    graph128,
    graph256,

    -- * Helpers
    rootPkg,
    leafPkg,
    midPkg,
) where

import CabalDepGraph.Graph (DepGraph, buildGraph)
import CabalDepGraph.Types (
    AppError,
    PackageName,
    mkModuleCount,
    mkPackageInfo,
    mkPackageName,
 )
import Data.Set (Set)
import qualified Data.Set as Set
import qualified Data.Text as T

------------------------------------------------------------------------
-- Synthetic graph descriptor
------------------------------------------------------------------------

data SyntheticGraph = SyntheticGraph
    { sgGraph :: !DepGraph
    -- ^ The built dependency graph.
    , sgSize :: !Int
    -- ^ Number of packages in the graph.
    , sgRoot :: !PackageName
    -- ^ The root package (depends on everything else in the chain).
    , sgLeaf :: !PackageName
    -- ^ The leaf package (no internal dependencies).
    , sgMid :: !PackageName
    -- ^ A mid-chain package (roughly halfway through the chain).
    }

-- | Build a synthetic graph of the given size.
--
-- Topology: linear chain root → pkg1 → pkg2 → … → leaf, plus each even
-- package additionally depends on the next-odd package (creates a fan that
-- makes blast-radius and hub-score non-trivial).
--
-- Panics at fixture-build time if 'buildGraph' returns @Left@ (indicates
-- a bug in the fixture, not in the query under test).
mkSyntheticGraph :: Int -> SyntheticGraph
mkSyntheticGraph n
    | n < 2 = error "mkSyntheticGraph: need at least 2 packages"
    | otherwise =
        let pkgNames = map mkPkgName [0 .. n - 1]
            pkgInfos =
                [ mkPackageInfo
                    (pkgNames !! i)
                    (pkgPath i)
                    (depsFor pkgNames i n)
                    (mkModuleCount (moduleCountFor i))
                | i <- [0 .. n - 1]
                ]
            graph = fromRight "mkSyntheticGraph" (buildGraph pkgInfos)
         in SyntheticGraph
                { sgGraph = graph
                , sgSize = n
                , sgRoot = mkPkgName 0
                , sgLeaf = mkPkgName (n - 1)
                , sgMid = mkPkgName (n `div` 2)
                }

-- | Named accessor for the root package of a 'SyntheticGraph'.
rootPkg :: SyntheticGraph -> PackageName
rootPkg = sgRoot

-- | Named accessor for the leaf package of a 'SyntheticGraph'.
leafPkg :: SyntheticGraph -> PackageName
leafPkg = sgLeaf

-- | Named accessor for the mid package of a 'SyntheticGraph'.
midPkg :: SyntheticGraph -> PackageName
midPkg = sgMid

------------------------------------------------------------------------
-- Standard fixtures
------------------------------------------------------------------------

graph64 :: SyntheticGraph
graph64 = mkSyntheticGraph 64

graph128 :: SyntheticGraph
graph128 = mkSyntheticGraph 128

graph256 :: SyntheticGraph
graph256 = mkSyntheticGraph 256

------------------------------------------------------------------------
-- Internal helpers
------------------------------------------------------------------------

mkPkgName :: Int -> PackageName
mkPkgName i = mkPackageName ("pkg-" <> T.pack (show i))

pkgPath :: Int -> FilePath
pkgPath i = "pkg-" <> show i <> "/pkg-" <> show i <> ".cabal"

-- | Each package has a deterministic module count: 1 + (i `mod` 20).
-- This ensures counts are non-zero and vary across packages.
moduleCountFor :: Int -> Int
moduleCountFor i = 1 + (i `mod` 20)

-- | Build the internal dependency set for package @i@ in a graph of size @n@.
--
-- Topology:
--   * Package @i@ depends on package @i+1@ if @i+1 < n@ (linear chain).
--   * Package @i@ additionally depends on package @i+2@ if @i@ is even
--     and @i+2 < n@ (skip edges, creating fan-in at odd packages).
depsFor :: [PackageName] -> Int -> Int -> Set PackageName
depsFor names i n =
    let chain = [i + 1 | i + 1 < n]
        skip = [i + 2 | even i, i + 2 < n]
     in Set.fromList [names !! j | j <- chain <> skip]

fromRight :: String -> Either AppError a -> a
fromRight _ (Right x) = x
fromRight ctx (Left e) = error (ctx <> ": unexpected Left: " <> show e)
