{- | Library-callable entrypoint for the cabal-dep-graph pipeline.

Provides 'runCliOptions' as a pure-IO dispatch surface that acceptance
tests can invoke without shelling out to the binary.

cabal-graph-9mb.4.5 entrypoint implementation.
-}
module CabalDepGraph.App (
    -- * Result-preserving entrypoints (exit code retained)
    runCliOptionsResult,
    runCliOptionsInDirResult,

    -- * Text-only wrappers (backward compat)
    runCliOptions,
    runCliOptionsInDir,
) where

import CabalDepGraph.Build (GraphBuildResult (..), ParseReport (..))
import CabalDepGraph.CabalParser (parseCabalFile)
import CabalDepGraph.Cli (CliOptions (..), Command (..), renderHelpText)
import CabalDepGraph.Discovery (filterDiscoveryScope)
import CabalDepGraph.Git (GitOps (..), mkGitOps, mkGitOpsInDir)
import CabalDepGraph.Graph (buildGraph)
import CabalDepGraph.Runner (RunResult (..), runEvolutionCommand, runOnGraph, runOnGraphDelta)
import CabalDepGraph.Types (
    AppError (..),
    DeltaRange (..),
    DiscoveryScope,
    PackageInfo,
    ParseError,
    Rev,
    mkRev,
 )
import Control.Exception (SomeException, try)
import Data.Either (partitionEithers)
import Data.List (isSuffixOf)
import Data.List.NonEmpty (NonEmpty ((:|)))
import Data.Text (Text)
import qualified Data.Text as T
import System.Exit (ExitCode (..))
import Prelude hiding (readFile)

{- | Run the full CLI pipeline for the given 'CliOptions', returning either
an 'AppError' or the full 'RunResult' (rendered text plus exit code).

Uses production 'mkGitOps' (process CWD) and the existing 'Runner' dispatch
paths, preserving exact behaviour parity with the @Main@ executable entry
point.

cabal-graph-9mb.4.5
-}
runCliOptionsResult :: CliOptions -> IO (Either AppError RunResult)
runCliOptionsResult = runCliOptionsWithOpsResult mkGitOps

{- | Like 'runCliOptionsResult' but runs all git commands inside the given
directory.

Useful for acceptance helpers that create real git repositories in temp dirs
without changing the process working directory.

cabal-graph-9mb.4.5
-}
runCliOptionsInDirResult :: FilePath -> CliOptions -> IO (Either AppError RunResult)
runCliOptionsInDirResult dir = runCliOptionsWithOpsResult (mkGitOpsInDir dir)

{- | Run the full CLI pipeline for the given 'CliOptions', returning either
an 'AppError' or the rendered output 'Text'.

Uses production 'mkGitOps' (process CWD) and the existing 'Runner' dispatch
paths, preserving exact behaviour parity with the @Main@ executable entry
point.

This is a backward-compatible text-only wrapper over 'runCliOptionsResult'.

cabal-graph-9mb.4.5
-}
runCliOptions :: CliOptions -> IO (Either AppError Text)
runCliOptions opts = fmap rrOutput <$> runCliOptionsResult opts

{- | Like 'runCliOptions' but runs all git commands inside the given directory.

Useful for acceptance tests that create real git repositories in temp dirs
without changing the process working directory.

This is a backward-compatible text-only wrapper over 'runCliOptionsInDirResult'.

cabal-graph-9mb.4.5
-}
runCliOptionsInDir :: FilePath -> CliOptions -> IO (Either AppError Text)
runCliOptionsInDir dir opts = fmap rrOutput <$> runCliOptionsInDirResult dir opts

-- | Internal dispatch shared by result-preserving entrypoints.
runCliOptionsWithOpsResult :: GitOps IO -> CliOptions -> IO (Either AppError RunResult)
runCliOptionsWithOpsResult ops opts =
    case cliCommand opts of
        CmdHelp -> pure (Right (RunResult renderHelpText ExitSuccess))
        _ -> case cliEvolution opts of
            Just _ -> do
                evoResult <- runEvolutionCommand ops opts
                pure $ case evoResult of
                    Left err -> Left err
                    Right txt -> Right (RunResult txt ExitSuccess)
            Nothing -> case cliDelta opts of
                Just dr -> do
                    let scope = cliDiscoveryScope opts
                    revsResult <- resolveDeltaRangeIO ops dr
                    case revsResult of
                        Left err -> pure (Left err)
                        Right (baseRev, headRev) -> do
                            -- DISCOVERY_SCOPE-SC-005: same filters for both delta endpoints
                            baseGbrResult <- buildGraphAtRevIO ops scope baseRev
                            case baseGbrResult of
                                Left err -> pure (Left err)
                                Right baseGbr -> do
                                    headGbrResult <- buildGraphAtRevIO ops scope headRev
                                    case headGbrResult of
                                        Left err -> pure (Left err)
                                        Right headGbr ->
                                            pure $
                                                runOnGraphDelta opts (gbrGraph baseGbr) (gbrGraph headGbr)
                Nothing -> do
                    let scope = cliDiscoveryScope opts
                    gbrResult <- buildGraphAtRevIO ops scope (mkRev "HEAD")
                    case gbrResult of
                        Left err -> pure (Left err)
                        Right gbr ->
                            pure $ runOnGraph opts (gbrGraph gbr)

------------------------------------------------------------------------
-- Git helpers (mirrors Main.hs)
------------------------------------------------------------------------

{- | Build the dependency graph at an explicit revision using the production
'GitOps IO', converting any exception to 'GitError'.

DISCOVERY_SCOPE-FR-001 / DISCOVERY_SCOPE-FR-003: applies scope filtering
in-process after .cabal extension filtering.
-}
buildGraphAtRevIO :: GitOps IO -> DiscoveryScope -> Rev -> IO (Either AppError GraphBuildResult)
buildGraphAtRevIO ops scope rev = do
    filesResult <- tryGit (listFiles ops rev)
    case filesResult of
        Left err -> pure (Left err)
        Right allFiles -> do
            let cabalPaths = filter (".cabal" `isSuffixOf`) allFiles
            -- DISCOVERY_SCOPE-FR-001 / SC-003 / SC-015: apply scope in-process
            let scopedPaths = filterDiscoveryScope scope cabalPaths
            -- DISCOVERY_SCOPE-EDGE-001: empty scope error
            case (cabalPaths, scopedPaths) of
                (_ : _, []) -> pure (Left (NoEligibleCabalFiles scope))
                _ -> do
                    readResults <- mapM (readAndParseIO ops rev) scopedPaths
                    case sequence readResults of
                        Left err -> pure (Left err)
                        Right perFile -> do
                            let (parseErrors, pkgs) = partitionEithers perFile
                            case buildGraph pkgs of
                                Left err -> pure (Left err)
                                Right graph -> do
                                    let report = case parseErrors of
                                            [] -> ParseClean
                                            e : es -> ParseWithErrors (e :| es)
                                    pure (Right (GraphBuildResult graph scopedPaths report))

readAndParseIO ::
    GitOps IO ->
    Rev ->
    FilePath ->
    IO (Either AppError (Either ParseError PackageInfo))
readAndParseIO ops rev path = do
    bytesResult <- tryGit (CabalDepGraph.Git.readFile ops rev path)
    pure $ case bytesResult of
        Left err -> Left err
        Right bytes -> Right (parseCabalFile path bytes)

-- | Run an IO git action, wrapping any exception as 'GitError'.
tryGit :: IO a -> IO (Either AppError a)
tryGit action = do
    res <- tryAnySomeException action
    pure $ case res of
        Left ex -> Left (GitError (T.pack (show ex)))
        Right v -> Right v

tryAnySomeException :: IO a -> IO (Either SomeException a)
tryAnySomeException = try

{- | Resolve a 'DeltaRange' to a concrete @(base, head)@ revision pair in IO.

  * 'DefaultDelta'      — calls @mergeBase "main" "HEAD"@ first; falls back
                          to @"master"@ when that fails; returns 'NoBaseBranch'
                          when both fail.
  * 'ExplicitBase' b    — returns @(b, "HEAD")@ directly.
  * 'ExplicitRange' b h — returns @(b, h)@ directly.

cabal-graph-9mb.4.5
-}
resolveDeltaRangeIO :: GitOps IO -> DeltaRange -> IO (Either AppError (Rev, Rev))
resolveDeltaRangeIO ops DefaultDelta = do
    resMain <- tryGit (mergeBase ops (mkRev "main") (mkRev "HEAD"))
    case resMain of
        Right base -> pure (Right (base, mkRev "HEAD"))
        Left _ -> do
            resMaster <- tryGit (mergeBase ops (mkRev "master") (mkRev "HEAD"))
            case resMaster of
                Right base -> pure (Right (base, mkRev "HEAD"))
                Left _ -> pure (Left NoBaseBranch)
resolveDeltaRangeIO _ops (ExplicitBase rev) =
    pure (Right (rev, mkRev "HEAD"))
resolveDeltaRangeIO _ops (ExplicitRange base hd) =
    pure (Right (base, hd))
