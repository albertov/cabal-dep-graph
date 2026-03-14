module Main (main) where

import CabalDepGraph.Cli (CliOptions (..), Command (..), parseCliArgs, renderHelpText)
import CabalDepGraph.Error (printAppErrorAndExit)
import Data.Text qualified as T
import System.Environment (getArgs)
import System.Exit (exitSuccess)

main :: IO ()
main = do
    args <- getArgs
    case parseCliArgs args of
        Left err ->
            printAppErrorAndExit err
        Right opts ->
            case cliCommand opts of
                CmdHelp -> do
                    putStr (T.unpack renderHelpText)
                    exitSuccess
                cmd ->
                    putStrLn ("cabal-dep-graph: parsed " <> show cmd)
