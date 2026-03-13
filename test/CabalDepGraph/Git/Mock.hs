{- | Map-backed in-memory mock for 'GitOps'.

All git interaction is replaced by a pure 'Map' lookup so tests remain
unit-level with no external process.

GRAPH_CONSTRUCTION-FR-001 / GRAPH_CONSTRUCTION-FR-002 mock boundary.
-}
module CabalDepGraph.Git.Mock (
    -- * Error type
    GitMockError (..),

    -- * Smart constructor
    mockGitOps,
) where

import CabalDepGraph.Git (GitOps (..))
import CabalDepGraph.Types (Rev)
import Data.ByteString (ByteString)
import Data.Map.Strict (Map)
import qualified Data.Map.Strict as Map
import Prelude hiding (readFile)

------------------------------------------------------------------------
-- Error type
------------------------------------------------------------------------

{- | Errors that can be produced by the map-backed mock.

Each constructor encodes a distinct failure mode so callers can pattern-match
on the exact cause without inspecting text messages.
-}
data GitMockError
    = -- | The (rev, path) key was not found in the backing map.
      MockKeyNotFound Rev FilePath
    | -- | mergeBase is not supported by this stub.
      MockMergeBaseUnsupported
    | -- | logCabalCommits is not supported by this stub.
      MockLogUnsupported
    deriving (Show, Eq)

------------------------------------------------------------------------
-- Smart constructor (intentionally wrong stubs — RED phase)
------------------------------------------------------------------------

{- | Build a 'GitOps' backed by a pure map from @(Rev, FilePath)@ to
'ByteString'.

Intentional RED stubs:

* 'listFiles' — always returns @Right []@ regardless of the map contents
  (should return the files for the requested rev).
* 'readFile'  — always returns @Right mempty@ for existing keys instead of
  the actual bytes (should return the stored 'ByteString').
* Missing-key — returns @Left (MockKeyNotFound ...)@ (this part is correct so
  the missing-key test stays RED because the test asserts the specific
  constructor and the stub will raise an unrelated wrong answer for hit paths).
* 'mergeBase' / 'logCabalCommits' — return @Left@ stubs immediately.

GRAPH_CONSTRUCTION-FR-001 / GRAPH_CONSTRUCTION-FR-002
-}
mockGitOps :: Map (Rev, FilePath) ByteString -> GitOps (Either GitMockError)
mockGitOps store =
    GitOps
        { listFiles = mockListFiles store
        , readFile = mockReadFile store
        , mergeBase = \_r1 _r2 -> Left MockMergeBaseUnsupported
        , logCabalCommits = \_from _to -> Left MockLogUnsupported
        }

{- | Intentionally wrong: always returns @[]@ regardless of map contents.

RED: tests expecting per-rev file lists will fail.
-}
mockListFiles :: Map (Rev, FilePath) ByteString -> Rev -> Either GitMockError [FilePath]
mockListFiles _store _rev = Right []

{- | Intentionally wrong: returns @mempty@ for found keys instead of actual bytes.

RED: tests expecting exact byte content will fail for existing keys.
Missing keys correctly return @Left (MockKeyNotFound rev path)@.
-}
mockReadFile :: Map (Rev, FilePath) ByteString -> Rev -> FilePath -> Either GitMockError ByteString
mockReadFile store rev path =
    case Map.lookup (rev, path) store of
        Nothing -> Left (MockKeyNotFound rev path)
        Just _bytes -> Right mempty -- intentionally wrong: should be `Right bytes`
