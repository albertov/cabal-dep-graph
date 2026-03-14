module Main (main) where

import CabalDepGraph.App (runCliOptionsResult)
import CabalDepGraph.Cli (CliOptions (..), Command (..), parseCliArgs, renderHelpText)
import CabalDepGraph.Error (printAppErrorAndExit)
import CabalDepGraph.Runner (RunResult (..))
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import System.Environment (getArgs)
import System.Exit (exitSuccess, exitWith)

-- | Thin wrapper: parse CLI args, dispatch via 'runCliOptionsResult', and
-- print output then exit with the result's exit code, or propagate errors
-- as 'ExitFailure'.
--
-- All dispatch logic lives in 'CabalDepGraph.App.runCliOptionsResult'.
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
        _ -> do
            result <- runCliOptionsResult opts
            case result of
                Left err -> printAppErrorAndExit err
                Right rr -> do
                    TIO.putStr (rrOutput rr)
                    exitWith (rrExitCode rr)
