module Main (main) where

import CabalDepGraph.Build (GraphBuildResult (..), ParseReport (..))
import CabalDepGraph.CabalParser (parseCabalFile)
import CabalDepGraph.Cli (CliOptions (..), Command (..), parseCliArgs, renderHelpText)
import CabalDepGraph.Error (printAppErrorAndExit)
import CabalDepGraph.Git (GitOps (..), mkGitOps)
import CabalDepGraph.Graph (buildGraph)
import CabalDepGraph.Runner (RunResult (..), runEvolutionCommand, runOnGraph, runOnGraphDelta)
import CabalDepGraph.Types (
    AppError (..),
    DeltaRange (..),
    PackageInfo,
    ParseError,
    Rev,
    mkRev,
 )
import Control.Exception (SomeException, try)
import Data.Either (partitionEithers)
import Data.List (isSuffixOf)
import Data.List.NonEmpty (NonEmpty ((:|)))
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import System.Environment (getArgs)
import System.Exit (exitSuccess, exitWith)

{- | Build the dependency graph at an explicit revision using the production
'GitOps IO', converting any exception to 'GitError'.

This is the IO-lifted counterpart of 'buildGraphAtRev' in 'CabalDepGraph.Build'.
-}
buildGraphAtRevIO :: GitOps IO -> Rev -> IO (Either AppError GraphBuildResult)
buildGraphAtRevIO ops rev = do
    filesResult <- tryGit (listFiles ops rev)
    case filesResult of
        Left err -> pure (Left err)
        Right allFiles -> do
            let cabalPaths = filter (".cabal" `isSuffixOf`) allFiles
            readResults <- mapM (readAndParseIO ops rev) cabalPaths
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
                            pure (Right (GraphBuildResult graph cabalPaths report))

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
                          when both fail.  (DELTA_MODE-SC-005)
  * 'ExplicitBase' b    — returns @(b, "HEAD")@ directly.  (DELTA_MODE-SC-005)
  * 'ExplicitRange' b h — returns @(b, h)@ directly.  (DELTA_MODE-SC-006)

DELTA_MODE-FR-001 / DELTA_MODE-SC-005 / DELTA_MODE-SC-006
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

main :: IO ()
main = do
    args <- getArgs
    opts <- case parseCliArgs args of
        Left err -> printAppErrorAndExit err
        Right o -> pure o
    case cliCommand opts of
        CmdHelp -> do
            putStr (T.unpack renderHelpText)
            exitSuccess
        _ -> case cliEvolution opts of
            Just _ -> do
                result <- runEvolutionCommand mkGitOps opts
                case result of
                    Left err -> printAppErrorAndExit err
                    Right txt -> do
                        TIO.putStr txt
                        exitSuccess
            Nothing -> case cliDelta opts of
                -- DELTA_MODE-FR-001 / DELTA_MODE-SC-005 / DELTA_MODE-SC-006:
                -- When --delta is set, resolve base/head revisions, build both
                -- graphs, and dispatch via runOnGraphDelta for annotated output.
                Just dr -> do
                    revsResult <- resolveDeltaRangeIO mkGitOps dr
                    (baseRev, headRev) <- case revsResult of
                        Left err -> printAppErrorAndExit err
                        Right revs -> pure revs
                    baseGbrResult <- buildGraphAtRevIO mkGitOps baseRev
                    baseGbr <- case baseGbrResult of
                        Left err -> printAppErrorAndExit err
                        Right r -> pure r
                    headGbrResult <- buildGraphAtRevIO mkGitOps headRev
                    headGbr <- case headGbrResult of
                        Left err -> printAppErrorAndExit err
                        Right r -> pure r
                    case runOnGraphDelta opts (gbrGraph baseGbr) (gbrGraph headGbr) of
                        Left err -> printAppErrorAndExit err
                        Right rr -> do
                            TIO.putStr (rrOutput rr)
                            exitWith (rrExitCode rr)
                Nothing -> do
                    gbrResult <- buildGraphAtRevIO mkGitOps (mkRev "HEAD")
                    gbr <- case gbrResult of
                        Left err -> printAppErrorAndExit err
                        Right r -> pure r
                    case runOnGraph opts (gbrGraph gbr) of
                        Left err -> printAppErrorAndExit err
                        Right rr -> do
                            TIO.putStr (rrOutput rr)
                            exitWith (rrExitCode rr)
