module Main (main) where

import CabalDepGraph.Cli (CliOptions (..), parseCliArgs)
import System.Environment (getArgs)

main :: IO ()
main = do
    args <- getArgs
    case parseCliArgs args of
        Left err ->
            putStrLn ("cabal-dep-graph: " <> show err)
        Right opts ->
            putStrLn ("cabal-dep-graph: parsed " <> show (cliCommand opts))
