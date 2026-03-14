module Main (main) where

import CabalDepGraph.Build (GraphBuildResult (..), ParseReport (..))
import CabalDepGraph.CabalParser (parseCabalFile)
import CabalDepGraph.Cli (CliOptions (..), Command (..), parseCliArgs, renderHelpText)
import CabalDepGraph.Error (printAppErrorAndExit)
import CabalDepGraph.Git (GitOps (..), mkGitOps)
import CabalDepGraph.Graph (buildGraph)
import CabalDepGraph.Runner (RunResult (..), runEvolutionCommand, runOnGraph)
import CabalDepGraph.Types (AppError (..), PackageInfo, ParseError, Rev, mkRev)
import Control.Exception (SomeException, try)
import Data.Either (partitionEithers)
import Data.List (isSuffixOf)
import Data.List.NonEmpty (NonEmpty ((:|)))
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import System.Environment (getArgs)
import System.Exit (exitSuccess, exitWith)

{- | Run the build pipeline using the production 'GitOps IO'.

Mirrors the logic of 'buildGraphAtRev' but in the 'IO' monad,
converting Shelly exceptions to 'GitError' via 'try'.
-}
buildGraphAtRevIO :: GitOps IO -> IO (Either AppError GraphBuildResult)
buildGraphAtRevIO ops = do
    let rev = mkRev "HEAD"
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
            Nothing -> do
                gbrResult <- buildGraphAtRevIO mkGitOps
                gbr <- case gbrResult of
                    Left err -> printAppErrorAndExit err
                    Right r -> pure r
                case runOnGraph opts (gbrGraph gbr) of
                    Left err -> printAppErrorAndExit err
                    Right rr -> do
                        TIO.putStr (rrOutput rr)
                        exitWith (rrExitCode rr)
