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
import CabalDepGraph.Git (GitOps (..))
import CabalDepGraph.Graph (DepGraph, buildGraph)
import CabalDepGraph.Types (AppError (..), PackageInfo, ParseError, Rev, peMessage, pePath)
import Data.List (isSuffixOf)
import Data.List.NonEmpty (NonEmpty)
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
    -- ^ Summary of parse outcomes across all discovered .cabal files.
    -- 'ParseClean' when all files parsed successfully;
    -- 'ParseWithErrors' when one or more files failed to parse.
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
  * @GitError msg@ when a git operation fails.

NOTE: The 'gbrParseReport' field is always 'ParseClean' in the current
implementation (fail-fast on parse error via 'mapM'). Continue-on-error
behaviour (GRAPH_CONSTRUCTION-SC-007) is not yet implemented; tests for
it will fail at RED.

GRAPH_CONSTRUCTION-FR-001 / GRAPH_CONSTRUCTION-FR-002
GRAPH_CONSTRUCTION-SC-004 / GRAPH_CONSTRUCTION-SC-005
-}
buildGraphAtRev ::
    (Show e) =>
    GitOps (Either e) ->
    Rev ->
    Either AppError GraphBuildResult
buildGraphAtRev ops rev = do
    -- FR-001: list all files at the revision
    allFiles <-
        mapLeft (GitError . T.pack . show) $
            listFiles ops rev
    -- FR-001: filter to .cabal paths in Haskell
    let cabalPaths = filter (".cabal" `isSuffixOf`) allFiles
    -- FR-002: read and parse each discovered cabal file (fail-fast; SC-007 not yet implemented)
    pkgs <- mapM (readAndParse ops rev) cabalPaths
    -- Build the dependency graph from all parsed packages
    graph <- buildGraph pkgs
    -- ParseClean stub: continue-on-error (FR-003/SC-007) not yet implemented
    pure (GraphBuildResult graph cabalPaths ParseClean)

{- | Read a single .cabal file at the given revision and parse it.

Returns @Left (GitError ...)@ if the read fails, or
@Left (CabalParseError path msg)@ if parsing fails.

GRAPH_CONSTRUCTION-FR-002
-}
readAndParse ::
    (Show e) =>
    GitOps (Either e) ->
    Rev ->
    FilePath ->
    Either AppError PackageInfo
readAndParse ops rev path = do
    bytes <-
        mapLeft (GitError . T.pack . show) $
            readFile ops rev path
    mapLeft (\pe -> CabalParseError (pePath pe) (peMessage pe)) $
        parseCabalFile path bytes

------------------------------------------------------------------------
-- Helpers
------------------------------------------------------------------------

mapLeft :: (a -> b) -> Either a c -> Either b c
mapLeft f (Left a) = Left (f a)
mapLeft _ (Right c) = Right c
