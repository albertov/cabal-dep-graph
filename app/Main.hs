module Main (main) where

import CabalDepGraph.Cli (CliOptions (..), parseCliArgs)
import CabalDepGraph.Error (printAppErrorAndExit)
import System.Environment (getArgs)

main :: IO ()
main = do
    args <- getArgs
    case parseCliArgs args of
        Left err ->
            printAppErrorAndExit err
        Right opts ->
            putStrLn ("cabal-dep-graph: parsed " <> show (cliCommand opts))
