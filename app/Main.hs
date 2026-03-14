module Main (main) where

import CabalDepGraph.App (runCliOptions)
import CabalDepGraph.Cli (CliOptions (..), Command (..), parseCliArgs, renderHelpText)
import CabalDepGraph.Error (printAppErrorAndExit)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import System.Environment (getArgs)
import System.Exit (exitSuccess)

-- | Thin wrapper: parse CLI args, dispatch via 'runCliOptions', and
-- print output or propagate errors as 'ExitFailure'.
--
-- All dispatch logic lives in 'CabalDepGraph.App.runCliOptions'.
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
            result <- runCliOptions opts
            case result of
                Left err -> printAppErrorAndExit err
                Right txt -> TIO.putStr txt
