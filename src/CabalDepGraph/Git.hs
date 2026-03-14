{- | Git interaction primitives for cabal-dep-graph.

All git I/O goes through the 'GitOps' service record; production
implementations use Shelly for process execution.
-}
module CabalDepGraph.Git (
    -- * Service record
    GitOps (..),

    -- * Production implementation
    mkGitOps,

    -- * Directory-scoped production implementation
    mkGitOpsInDir,

    -- * Injectable-runner implementation (for testing)

    -- | GRAPH_CONSTRUCTION-NFR-001: all git interaction via controlled boundary.
    mkGitOpsWithRunner,
) where

import CabalDepGraph.Types (CommitSHA, Rev, mkCommitSHA, mkRev, unRev)
import Control.Applicative ((<|>))
import Data.ByteString (ByteString)
import Data.List (isSuffixOf)
import Data.Text (Text)
import qualified Data.Text as T
import Data.Text.Encoding (encodeUtf8)
import Data.Time.Clock (UTCTime)
import Data.Time.Format (defaultTimeLocale, parseTimeM)
import Shelly (run, shelly, silently)
import System.Directory (withCurrentDirectory)
import Prelude hiding (readFile)

------------------------------------------------------------------------
-- Service record
------------------------------------------------------------------------

{- | Operations for interacting with a git repository.

All fields are strict to avoid thunk accumulation.
-}
data GitOps m = GitOps
    { listFiles :: !(Rev -> m [FilePath])
    {- ^ List all files tracked by git at the given revision
    (GRAPH_CONSTRUCTION-FR-001: discover cabal files via git ls-tree).
    -}
    , readFile :: !(Rev -> FilePath -> m ByteString)
    {- ^ Read the raw byte content of a file at the given revision
    (GRAPH_CONSTRUCTION-FR-002: read file contents via git show).
    -}
    , mergeBase :: !(Rev -> Rev -> m Rev)
    -- ^ Compute the merge-base of two revisions.
    , logCabalCommits :: !(Rev -> Rev -> m [(CommitSHA, UTCTime)])
    -- ^ List commits that touched @.cabal@ files between two revisions.
    }

------------------------------------------------------------------------
-- Production implementation
------------------------------------------------------------------------

{- | Construct a production 'GitOps' backed by Shelly process calls.

GRAPH_CONSTRUCTION-NFR-001: all git interaction via shelly proc.
-}
mkGitOps :: GitOps IO
mkGitOps = mkGitOpsWithRunner gitRun

{- | Construct a production 'GitOps IO' that runs all git commands inside
the given directory.

This is the same as 'mkGitOps' but wraps each command in
'System.Directory.withCurrentDirectory', enabling callers (such as
acceptance tests) to target a specific git repository without changing
the process working directory globally.

cabal-graph-9mb.4.5
-}
mkGitOpsInDir :: FilePath -> GitOps IO
mkGitOpsInDir dir = mkGitOpsWithRunner (gitRunInDir dir)

{- | Construct a 'GitOps IO' using a caller-supplied runner for git commands.

The runner receives the list of arguments (without the leading @\"git\"@) and
returns stdout as 'Text'.  This is the controlled boundary required by
GRAPH_CONSTRUCTION-NFR-001 and used by tests to spy on invocation shape.

GRAPH_CONSTRUCTION-NFR-001: all git interaction via controlled boundary.
GRAPH_CONSTRUCTION-FR-001: listFiles invokes runner with exact ls-tree argv.
GRAPH_CONSTRUCTION-FR-002: readFile invokes runner with exact show argv.
-}
mkGitOpsWithRunner :: ([Text] -> IO Text) -> GitOps IO
mkGitOpsWithRunner runner =
    GitOps
        { listFiles = runnerListFiles runner
        , readFile = runnerReadFile runner
        , mergeBase = runnerMergeBase runner
        , logCabalCommits = runnerLogCabalCommits runner
        }

{- | Run a git command via Shelly, returning trimmed stdout.

GRAPH_CONSTRUCTION-NFR-001: shelly proc boundary.
-}
gitRun :: [Text] -> IO Text
gitRun args = shelly . silently $ run "git" args

{- | Run a git command via Shelly inside a specific directory.

Wraps 'gitRun' with 'System.Directory.withCurrentDirectory' so that
git operates on the given repository rather than the process CWD.

cabal-graph-9mb.4.5
-}
gitRunInDir :: FilePath -> [Text] -> IO Text
gitRunInDir dir args = withCurrentDirectory dir (gitRun args)

{- | GRAPH_CONSTRUCTION-FR-001 + GRAPH_CONSTRUCTION-NFR-001

Runs @git ls-tree -r --name-only \<rev\>@ and returns all .cabal file paths.
-}
runnerListFiles :: ([Text] -> IO Text) -> Rev -> IO [FilePath]
runnerListFiles runner rev = do
    out <- runner ["ls-tree", "-r", "--name-only", unRev rev]
    let allFiles = filter (not . T.null) (T.lines out)
    pure $
        filter (".cabal" `isSuffixOf`) $
            map T.unpack allFiles

{- | GRAPH_CONSTRUCTION-FR-002 + GRAPH_CONSTRUCTION-SC-004 + GRAPH_CONSTRUCTION-SC-005
+ GRAPH_CONSTRUCTION-NFR-001

Runs @git show \<rev\>:\<path\>@ and returns the file content as 'ByteString'.
The 'encodeUtf8' mirrors what @readProcess@ + 'BC8.pack' does in the tests.
-}
runnerReadFile :: ([Text] -> IO Text) -> Rev -> FilePath -> IO ByteString
runnerReadFile runner rev path = do
    let ref = unRev rev <> ":" <> T.pack path
    out <- runner ["show", ref]
    pure (encodeUtf8 out)

{- | GRAPH_CONSTRUCTION-NFR-001

Runs @git merge-base \<rev1\> \<rev2\>@ and returns the result as 'Rev'.
-}
runnerMergeBase :: ([Text] -> IO Text) -> Rev -> Rev -> IO Rev
runnerMergeBase runner rev1 rev2 = do
    out <- runner ["merge-base", unRev rev1, unRev rev2]
    pure (mkRev (T.strip out))

{- | GRAPH_CONSTRUCTION-NFR-001

Runs @git log \<from\>..\<to\> --pretty=format:\"%H %aI\" -- *.cabal@
and parses each line into a @(CommitSHA, UTCTime)@ pair, skipping
malformed lines.
-}
runnerLogCabalCommits :: ([Text] -> IO Text) -> Rev -> Rev -> IO [(CommitSHA, UTCTime)]
runnerLogCabalCommits runner from to = do
    let range = unRev from <> ".." <> unRev to
    out <- runner ["log", range, "--pretty=format:%H %aI", "--", "*.cabal"]
    let ls = filter (not . T.null) (T.lines out)
    pure (concatMap parseLine ls)
  where
    parseLine :: Text -> [(CommitSHA, UTCTime)]
    parseLine line =
        case T.splitAt 40 line of
            (sha, rest)
                | T.length sha == 40
                , Just ts <- parseISO8601 (T.unpack (T.drop 1 rest))
                , Right csha <- mkCommitSHA sha ->
                    [(csha, ts)]
            _ -> []

    parseISO8601 :: String -> Maybe UTCTime
    parseISO8601 s =
        parseTimeM True defaultTimeLocale "%Y-%m-%dT%H:%M:%S%z" s
            <|> parseTimeM True defaultTimeLocale "%Y-%m-%dT%H:%M:%S%Z" s
