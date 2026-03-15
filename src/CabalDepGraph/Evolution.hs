{-# OPTIONS_GHC -Wno-redundant-constraints #-}

module CabalDepGraph.Evolution (
    withEvolution,
    withEvolutionIO,
) where

import CabalDepGraph.Build (GraphBuildResult (..), buildGraphAtRev)
import CabalDepGraph.Git (GitOps (..))
import CabalDepGraph.Graph (DepGraph)
import CabalDepGraph.Types (
    AppError (GitError),
    CommitSHA,
    DiscoveryScope,
    EvolutionPoint (..),
    EvolutionRange (..),
    Rev,
    mkRev,
    unCommitSHA,
 )
import Control.Exception (SomeException, try)
import Data.Bifunctor (first)
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.IO as TIO
import Data.Time.Clock (UTCTime)
import System.IO (Handle, hFlush)

{- | EVOLUTION_MODE-FR-002 / EVOLUTION_MODE-FR-003

Compute a metric series across all cabal-touching commits in the given range.
For each commit returned by 'logCabalCommits', builds the dependency graph at
that revision and applies the metric function, preserving commit order.

Returns 'Left (GitError ...)' if 'logCabalCommits' fails, or if any
per-revision graph build fails.
-}
withEvolution ::
    (Show e) =>
    GitOps (Either e) ->
    DiscoveryScope ->
    EvolutionRange ->
    (DepGraph -> a) ->
    Either AppError [EvolutionPoint a]
withEvolution ops scope range metric = do
    commits <-
        first (GitError . T.pack . show) $
            logCabalCommits ops (erFrom range) (erTo range)
    mapM buildPoint commits
  where
    buildPoint (sha, ts) = do
        let rev = mkRev (unCommitSHA sha)
        -- DISCOVERY_SCOPE-FR-003 / DISCOVERY_SCOPE-SC-006: same scope at every revision
        gbr <- buildGraphAtRev ops scope rev
        let value = metric (gbrGraph gbr)
        pure (EvolutionPoint sha ts value)

{- | EVOLUTION_MODE-SC-003 / EVOLUTION_MODE-SC-011 / EVOLUTION_MODE-SC-012

IO variant of 'withEvolution': evaluates a metric at each cabal-touching commit
in the given range.  When the range contains more than 10 commits, emits
progress lines to the supplied 'Handle' (typically stderr).

Returns 'Left (GitError ...)' if 'logCabalCommits' throws, or if any
per-revision metric call returns 'Left'.  On first metric error, aborts
and returns that error.
-}
withEvolutionIO ::
    Handle ->
    GitOps IO ->
    EvolutionRange ->
    (Rev -> IO (Either AppError a)) ->
    IO (Either AppError [EvolutionPoint a])
withEvolutionIO h ops range f = do
    commitsResult <- tryGitIO (logCabalCommits ops (erFrom range) (erTo range))
    case commitsResult of
        Left err -> pure (Left err)
        Right commits -> do
            let total = length commits
                emitProgress = total > 10
            buildPoints h emitProgress total commits f

-- | Build a list of 'EvolutionPoint' values, emitting progress when requested.
buildPoints ::
    Handle ->
    Bool ->
    Int ->
    [(CommitSHA, UTCTime)] ->
    (Rev -> IO (Either AppError a)) ->
    IO (Either AppError [EvolutionPoint a])
buildPoints h emitProgress total commits f =
    go 0 commits []
  where
    go _ [] acc = pure (Right (reverse acc))
    go idx ((sha, ts) : rest) acc = do
        let rev = mkRev (unCommitSHA sha)
            current = idx + 1
        metricResult <- f rev
        case metricResult of
            Left err -> pure (Left err)
            Right value -> do
                let pt = EvolutionPoint sha ts value
                when emitProgress $
                    emitProgressLine h current total (unCommitSHA sha)
                go current rest (pt : acc)

-- | Emit a single progress line to the given handle.
emitProgressLine :: Handle -> Int -> Int -> Text -> IO ()
emitProgressLine h current total sha = do
    TIO.hPutStrLn h (progressMsg current total sha)
    hFlush h

-- | Format a progress message containing the \"progress\" token.
progressMsg :: Int -> Int -> Text -> Text
progressMsg current total sha =
    "progress "
        <> T.pack (show current)
        <> "/"
        <> T.pack (show total)
        <> " "
        <> sha

-- | Run an IO git action, converting any exception to 'GitError'.
tryGitIO :: IO a -> IO (Either AppError a)
tryGitIO action = do
    res <- tryAnySomeException action
    pure $ case res of
        Left ex -> Left (GitError (T.pack (show ex)))
        Right v -> Right v

tryAnySomeException :: IO a -> IO (Either SomeException a)
tryAnySomeException = try

-- | 'when' lifted into 'IO'.
when :: Bool -> IO () -> IO ()
when True action = action
when False _ = pure ()
