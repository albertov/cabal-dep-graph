module Main (main) where

import Criterion.Main

main :: IO ()
main =
    defaultMain
        [ bgroup
            "scaffold"
            [ bench "placeholder" $ nf (+ 1) (0 :: Int)
            ]
        ]
