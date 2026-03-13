{- | Implementation of the cabal file parser.

Parses @.cabal@ bytes using the Cabal-syntax library and extracts:

  * The package name (FR-001/FR-002).
  * All dependencies from every component, including conditional branches
    (FR-003/FR-004, SC-006–SC-010).
  * Module count: sum of @exposed-modules@ + @other-modules@ across all
    components (FR-006, SC-013/SC-014).
-}
module CabalDepGraph.CabalParser (
    parseCabalFile,
) where

import CabalDepGraph.Types (
    PackageInfo,
    PackageName,
    ParseError,
    mkModuleCount,
    mkPackageInfo,
    mkPackageName,
    mkParseError,
 )
import Data.ByteString (ByteString)
import qualified Data.List.NonEmpty as NE
import Data.Set (Set)
import qualified Data.Set as Set
import qualified Data.Text as T
import qualified Distribution.Package as Cabal
import qualified Distribution.PackageDescription as PD
import Distribution.PackageDescription.Parsec (parseGenericPackageDescription, runParseResult)
import Distribution.Parsec.Error (PError (..))
import Distribution.Types.CondTree (CondBranch (..), CondTree (..))

{- | Parse a @.cabal@ file from its raw bytes.

Returns 'Left' 'ParseError' if the file cannot be parsed, or
'Right' 'PackageInfo' on success.

Dependencies are collected from ALL components (library, sub-libraries,
executables, test-suites, benchmarks) including conditional branches
(conditions are ignored — both branches are included conservatively).

Module count is the sum of @exposed-modules@ and @other-modules@ across
all components (@main-is@ is not counted).
-}
parseCabalFile :: FilePath -> ByteString -> Either ParseError PackageInfo
parseCabalFile path bytes =
    case snd (runParseResult (parseGenericPackageDescription bytes)) of
        Left (_mver, errs) ->
            Left (mkParseError path (formatErrors errs))
        Right gpd ->
            Right (extractPackageInfo path gpd)

-- ---------------------------------------------------------------------------
-- Internal helpers
-- ---------------------------------------------------------------------------

-- | Format a non-empty list of parse errors into a single 'T.Text'.
formatErrors :: NE.NonEmpty PError -> T.Text
formatErrors errs =
    T.intercalate "; " $
        fmap (\(PError _pos msg) -> T.pack msg) (NE.toList errs)

-- | Extract 'PackageInfo' from a successfully parsed 'PD.GenericPackageDescription'.
extractPackageInfo :: FilePath -> PD.GenericPackageDescription -> PackageInfo
extractPackageInfo path gpd =
    mkPackageInfo
        pkgName'
        path
        allDeps
        (mkModuleCount totalModules)
  where
    pkgName' =
        mkPackageName
            . T.pack
            . Cabal.unPackageName
            . Cabal.pkgName
            . PD.package
            . PD.packageDescription
            $ gpd

    (allDeps, totalModules) = collectAll gpd

-- ---------------------------------------------------------------------------
-- Dependency and module-count collection
-- ---------------------------------------------------------------------------

-- | Collect all dependencies and total module count from every component.
collectAll :: PD.GenericPackageDescription -> (Set PackageName, Int)
collectAll gpd = (deps, mods)
  where
    libPair =
        maybe (Set.empty, 0) collectLibTree (PD.condLibrary gpd)
    subLibPairs =
        map (collectLibTree . snd) (PD.condSubLibraries gpd)
    exePairs =
        map (collectExeTree . snd) (PD.condExecutables gpd)
    testPairs =
        map (collectTestTree . snd) (PD.condTestSuites gpd)
    benchPairs =
        map (collectBenchTree . snd) (PD.condBenchmarks gpd)

    allPairs = libPair : subLibPairs ++ exePairs ++ testPairs ++ benchPairs

    deps = Set.unions (map fst allPairs)
    mods = sum (map snd allPairs)

-- ---------------------------------------------------------------------------
-- CondTree traversal
-- ---------------------------------------------------------------------------

{- | Collect all dependencies from a 'CondTree', ignoring conditions.
Both the if-true and if-false branches are included conservatively.
-}
collectDepsFromTree :: CondTree v [PD.Dependency] a -> Set PackageName
collectDepsFromTree tree =
    depsFromConstraints (condTreeConstraints tree)
        `Set.union` Set.unions (map collectDepsFromBranch (condTreeComponents tree))

collectDepsFromBranch :: CondBranch v [PD.Dependency] a -> Set PackageName
collectDepsFromBranch branch =
    collectDepsFromTree (condBranchIfTrue branch)
        `Set.union` maybe Set.empty collectDepsFromTree (condBranchIfFalse branch)

-- | Convert a list of 'PD.Dependency' values to a 'Set' of our 'PackageName'.
depsFromConstraints :: [PD.Dependency] -> Set PackageName
depsFromConstraints =
    Set.fromList
        . map (mkPackageName . T.pack . Cabal.unPackageName . PD.depPkgName)

-- ---------------------------------------------------------------------------
-- Module counting per component kind
-- ---------------------------------------------------------------------------

-- | Collect deps and module count from a library 'CondTree'.
collectLibTree :: CondTree v [PD.Dependency] PD.Library -> (Set PackageName, Int)
collectLibTree tree =
    ( collectDepsFromTree tree
    , sumModsOverTree libModuleCount tree
    )

libModuleCount :: PD.Library -> Int
libModuleCount lib =
    length (PD.exposedModules lib)
        + length (PD.otherModules (PD.libBuildInfo lib))

-- | Collect deps and module count from an executable 'CondTree'.
collectExeTree :: CondTree v [PD.Dependency] PD.Executable -> (Set PackageName, Int)
collectExeTree tree =
    ( collectDepsFromTree tree
    , sumModsOverTree exeModuleCount tree
    )

exeModuleCount :: PD.Executable -> Int
exeModuleCount exe =
    length (PD.otherModules (PD.buildInfo exe))

-- | Collect deps and module count from a test-suite 'CondTree'.
collectTestTree :: CondTree v [PD.Dependency] PD.TestSuite -> (Set PackageName, Int)
collectTestTree tree =
    ( collectDepsFromTree tree
    , sumModsOverTree testModuleCount tree
    )

testModuleCount :: PD.TestSuite -> Int
testModuleCount ts =
    length (PD.otherModules (PD.testBuildInfo ts))

-- | Collect deps and module count from a benchmark 'CondTree'.
collectBenchTree :: CondTree v [PD.Dependency] PD.Benchmark -> (Set PackageName, Int)
collectBenchTree tree =
    ( collectDepsFromTree tree
    , sumModsOverTree benchModuleCount tree
    )

benchModuleCount :: PD.Benchmark -> Int
benchModuleCount bench =
    length (PD.otherModules (PD.benchmarkBuildInfo bench))

-- | Sum a module-count function over a 'CondTree', covering all branches.
sumModsOverTree :: (a -> Int) -> CondTree v c a -> Int
sumModsOverTree f tree =
    f (condTreeData tree)
        + sum (map (sumModsOverBranch f) (condTreeComponents tree))

sumModsOverBranch :: (a -> Int) -> CondBranch v c a -> Int
sumModsOverBranch f branch =
    sumModsOverTree f (condBranchIfTrue branch)
        + maybe 0 (sumModsOverTree f) (condBranchIfFalse branch)
