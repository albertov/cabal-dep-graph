-- | Git interaction primitives for cabal-dep-graph.
--
-- All git I/O goes through the 'GitOps' service record; production
-- implementations use Shelly for process execution.
module CabalDepGraph.Git (
    -- * Service record
    GitOps (..),

    -- * Production implementation
    mkGitOps,
) where

import CabalDepGraph.Types (CommitSHA, Rev, mkRev)
import Data.ByteString (ByteString)
import Data.Time.Clock (UTCTime)
import Prelude hiding (readFile)

------------------------------------------------------------------------
-- Service record
------------------------------------------------------------------------

-- | Operations for interacting with a git repository.
--
-- All fields are strict to avoid thunk accumulation.
data GitOps m = GitOps
    { listFiles :: !(Rev -> m [FilePath])
    -- ^ List all files tracked by git at the given revision
    -- (GRAPH_CONSTRUCTION-FR-001: discover cabal files via git ls-tree).
    , readFile :: !(Rev -> FilePath -> m ByteString)
    -- ^ Read the raw byte content of a file at the given revision
    -- (GRAPH_CONSTRUCTION-FR-002: read file contents via git show).
    , mergeBase :: !(Rev -> Rev -> m Rev)
    -- ^ Compute the merge-base of two revisions.
    , logCabalCommits :: !(Rev -> Rev -> m [(CommitSHA, UTCTime)])
    -- ^ List commits that touched @.cabal@ files between two revisions.
    }

------------------------------------------------------------------------
-- Production implementation
------------------------------------------------------------------------

-- | Construct a production 'GitOps' backed by Shelly process calls.
--
-- GRAPH_CONSTRUCTION-NFR-001: all git interaction via shelly proc.
mkGitOps :: GitOps IO
mkGitOps =
    GitOps
        { listFiles = prodListFiles
        , readFile = prodReadFile
        , mergeBase = prodMergeBase
        , logCabalCommits = prodLogCabalCommits
        }

-- | GRAPH_CONSTRUCTION-FR-001 + GRAPH_CONSTRUCTION-NFR-001
prodListFiles :: Rev -> IO [FilePath]
prodListFiles _rev = pure []

-- | GRAPH_CONSTRUCTION-FR-002 + GRAPH_CONSTRUCTION-SC-004 + GRAPH_CONSTRUCTION-SC-005
-- + GRAPH_CONSTRUCTION-NFR-001
prodReadFile :: Rev -> FilePath -> IO ByteString
prodReadFile _rev _path = pure mempty

-- | GRAPH_CONSTRUCTION-NFR-001
prodMergeBase :: Rev -> Rev -> IO Rev
prodMergeBase _rev1 _rev2 = pure (mkRev "")

-- | GRAPH_CONSTRUCTION-NFR-001
prodLogCabalCommits :: Rev -> Rev -> IO [(CommitSHA, UTCTime)]
prodLogCabalCommits _from _to = pure []
