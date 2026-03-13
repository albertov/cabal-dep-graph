{- | Line-delimited JSON (JSONL) encoder for pipeline usage.

Each 'encodeJsonLine' call serialises a single 'Value' to a compact JSON
object followed by exactly one @\n@ byte, making the output suitable for
line-oriented tools and streaming pipelines.

cabal-graph-9mb.9.1: stable record ordering is inherited from the
upstream 'renderXxx' renderers in "CabalDepGraph.Output.Json".
-}
module CabalDepGraph.Output.JsonLines (
    encodeJsonLine,
    encodeJsonLines,
) where

import Data.Aeson (Value)
import qualified Data.Aeson as Aeson
import Data.ByteString.Lazy (ByteString)
import qualified Data.ByteString.Lazy as BL

{- | Encode a single JSON 'Value' as one JSONL line (compact JSON + @\n@).

cabal-graph-9mb.9.1: each line is terminated by exactly one newline.
-}
encodeJsonLine :: Value -> ByteString
encodeJsonLine v = Aeson.encode v <> BL.singleton 0x0a

{- | Encode a list of JSON 'Value's, one per line, in input order.

cabal-graph-9mb.9.1: order must match the source list order.
'encodeJsonLines' [] returns the empty 'ByteString'.
-}
encodeJsonLines :: [Value] -> ByteString
encodeJsonLines = foldMap encodeJsonLine
