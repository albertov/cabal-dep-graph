{- | Pipeline: git revision → parse → DepGraph.

GRAPH_CONSTRUCTION-FR-001: discover .cabal files via git list and .cabal filter.
GRAPH_CONSTRUCTION-FR-002: read each discovered cabal via git show rev:path.
GRAPH_CONSTRUCTION-FR-003: parse each .cabal ByteString; parse failures reported with path+error, not silently ignored.
GRAPH_CONSTRUCTION-SC-004: discovered at HEAD → retrieve via git show HEAD:path.
GRAPH_CONSTRUCTION-SC-005: discovered at rev abc123 → retrieve via git show abc123:path.
GRAPH_CONSTRUCTION-SC-007: when a .cabal file has syntax errors, report path+error and continue processing remaining files.
-}
module CabalDepGraph.Build (
    -- * Result type
    GraphBuildResult (..),

    -- * Parse report
    ParseReport (..),

    -- * Pipeline
    buildGraphAtRev,
) where

import CabalDepGraph.CabalParser (parseCabalFile)
import CabalDepGraph.Discovery (filterDiscoveryScope)
import CabalDepGraph.Git (GitOps (..))
import CabalDepGraph.Graph (DepGraph, buildGraph)
import CabalDepGraph.Types (AppError (..), DiscoveryScope, PackageInfo, ParseError, Rev)
import Data.Either (partitionEithers)
import Data.List (isSuffixOf)
import Data.List.NonEmpty (NonEmpty ((:|)))
import qualified Data.Text as T
import Prelude hiding (readFile)

------------------------------------------------------------------------
-- Parse report
------------------------------------------------------------------------

{- | Summary of parse outcomes across all discovered .cabal files.

No boolean blindness: 'ParseClean' and 'ParseWithErrors' name the
actual states rather than a Boolean flag.

GRAPH_CONSTRUCTION-FR-003 / GRAPH_CONSTRUCTION-SC-007
-}
data ParseReport
    = -- | All .cabal files parsed without errors.
      ParseClean
    | -- | One or more .cabal files failed to parse; errors are collected here.
      ParseWithErrors !(NonEmpty ParseError)
    deriving (Show, Eq)

------------------------------------------------------------------------
-- Result type
------------------------------------------------------------------------

{- | Successful result of the build-graph pipeline.

Contains the constructed dependency graph, the list of .cabal paths
that were discovered and parsed at the requested revision, and a
summary of any parse errors encountered.

GRAPH_CONSTRUCTION-FR-001 / GRAPH_CONSTRUCTION-FR-002 / GRAPH_CONSTRUCTION-FR-003
-}
data GraphBuildResult = GraphBuildResult
    { gbrGraph :: !DepGraph
    -- ^ The constructed dependency graph.
    , gbrCabalPaths :: ![FilePath]
    -- ^ The .cabal paths discovered at the given revision.
    , gbrParseReport :: !ParseReport
    {- ^ Summary of parse outcomes across all discovered .cabal files.
    'ParseClean' when all files parsed successfully;
    'ParseWithErrors' when one or more files failed to parse.
    -}
    }
    deriving (Show, Eq)

------------------------------------------------------------------------
-- Pipeline
------------------------------------------------------------------------

{- | Run the full pipeline: list .cabal files at the given revision,
read each one, parse it, and build a dependency graph.

The @e@ type parameter is the error type produced by the underlying
git operations (e.g. @GitMockError@ in tests, @Text@ in production).

Returns @Left AppError@ only on fatal failures:
  * @DuplicatePackage name p1 p2@ when two packages share a name.
  * @GitError msg@ when a git read operation fails.
  * @NoEligibleCabalFiles@ when scope filters eliminate all candidates.

Parse failures are non-fatal: they are collected into 'ParseWithErrors'
in 'gbrParseReport', and processing continues for the remaining files.

GRAPH_CONSTRUCTION-FR-001 / GRAPH_CONSTRUCTION-FR-002 / GRAPH_CONSTRUCTION-FR-003
GRAPH_CONSTRUCTION-SC-003 / GRAPH_CONSTRUCTION-SC-015
GRAPH_CONSTRUCTION-SC-004 / GRAPH_CONSTRUCTION-SC-005 / GRAPH_CONSTRUCTION-SC-007
DISCOVERY_SCOPE-FR-001 / DISCOVERY_SCOPE-FR-003
-}
buildGraphAtRev ::
    (Show e) =>
    GitOps (Either e) ->
    DiscoveryScope ->
    Rev ->
    Either AppError GraphBuildResult
buildGraphAtRev ops scope rev = do
    -- FR-001: list all files at the revision
    allFiles <-
        mapLeft (GitError . T.pack . show) $
            listFiles ops rev
    -- FR-001 / SC-003: filter to .cabal paths first, then apply scope
    let cabalPaths = filter (".cabal" `isSuffixOf`) allFiles
    -- DISCOVERY_SCOPE-FR-001 / SC-003 / SC-015: apply scope in-process
    let scopedPaths = filterDiscoveryScope scope cabalPaths
    -- DISCOVERY_SCOPE-EDGE-001: empty scope error
    case (cabalPaths, scopedPaths) of
        (_ : _, []) -> Left (NoEligibleCabalFiles scope)
        _ -> pure ()
    -- FR-002 / FR-003 / SC-007: read and parse each file; git failures remain fatal,
    -- parse failures are accumulated and do not abort the pipeline
    results <- mapM (readAndParse ops rev) scopedPaths
    let (parseErrors, pkgs) = partitionEithers results
    -- Build the dependency graph from successfully parsed packages
    graph <- buildGraph pkgs
    -- FR-003 / SC-007: report any parse errors without failing
    let report = case parseErrors of
            [] -> ParseClean
            e : es -> ParseWithErrors (e :| es)
    pure (GraphBuildResult graph scopedPaths report)

{- | Read a single .cabal file at the given revision and attempt to parse it.

Returns @Left (GitError ...)@ (fatal) if the git read fails.
Returns @Right (Left ParseError)@ (non-fatal) if parsing fails.
Returns @Right (Right PackageInfo)@ on success.

GRAPH_CONSTRUCTION-FR-002 / GRAPH_CONSTRUCTION-FR-003
-}
readAndParse ::
    (Show e) =>
    GitOps (Either e) ->
    Rev ->
    FilePath ->
    Either AppError (Either ParseError PackageInfo)
readAndParse ops rev path = do
    bytes <-
        mapLeft (GitError . T.pack . show) $
            readFile ops rev path
    pure (parseCabalFile path bytes)

------------------------------------------------------------------------
-- Helpers
------------------------------------------------------------------------

mapLeft :: (a -> b) -> Either a c -> Either b c
mapLeft f (Left a) = Left (f a)
mapLeft _ (Right c) = Right c
