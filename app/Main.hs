module Main (main) where

import CabalDepGraph (scaffoldReady)

main :: IO ()
main
    | scaffoldReady = putStrLn "cabal-dep-graph: scaffold ready"
    | otherwise = putStrLn "cabal-dep-graph: scaffold not ready"
