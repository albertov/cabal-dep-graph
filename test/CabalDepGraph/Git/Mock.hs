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
import Data.List (isSuffixOf)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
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
-- Smart constructor
------------------------------------------------------------------------

{- | Build a 'GitOps' backed by a pure map from @(Rev, FilePath)@ to
'ByteString'.

* 'listFiles' — returns all paths whose key rev matches and whose
  'FilePath' ends with @\".cabal\"@.
* 'readFile'  — returns the exact stored 'ByteString' for an existing
  @(rev, path)@ key, or @Left (MockKeyNotFound rev path)@ when absent.
* 'mergeBase' / 'logCabalCommits' — unsupported; return @Left@ immediately.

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

{- | Return all '.cabal' paths stored for the requested revision.

Filters map keys by (1) matching @rev@ and (2) having a @\".cabal\"@ suffix.
The result is in unspecified order — callers should treat it as a set.
-}
mockListFiles :: Map (Rev, FilePath) ByteString -> Rev -> Either GitMockError [FilePath]
mockListFiles store rev =
    Right
        [ path
        | (r, path) <- Map.keys store
        , r == rev
        , ".cabal" `isSuffixOf` path
        ]

{- | Return the exact bytes stored for @(rev, path)@, or 'MockKeyNotFound'.

Performs a single map lookup — no fallback, no default.
-}
mockReadFile :: Map (Rev, FilePath) ByteString -> Rev -> FilePath -> Either GitMockError ByteString
mockReadFile store rev path =
    case Map.lookup (rev, path) store of
        Nothing -> Left (MockKeyNotFound rev path)
        Just bytes -> Right bytes
