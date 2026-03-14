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
    EvolutionPoint (..),
    EvolutionRange (..),
    Rev,
    mkRev,
    unCommitSHA,
 )
import Data.Bifunctor (first)
import qualified Data.Text as T
import System.IO (Handle)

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
    EvolutionRange ->
    (DepGraph -> a) ->
    Either AppError [EvolutionPoint a]
withEvolution ops range metric = do
    commits <-
        first (GitError . T.pack . show) $
            logCabalCommits ops (erFrom range) (erTo range)
    mapM buildPoint commits
  where
    buildPoint (sha, ts) = do
        let rev = mkRev (unCommitSHA sha)
        gbr <- buildGraphAtRev ops rev
        let value = metric (gbrGraph gbr)
        pure (EvolutionPoint sha ts value)

{- | EVOLUTION_MODE-SC-003 / EVOLUTION_MODE-SC-011 / EVOLUTION_MODE-SC-012

IO variant of 'withEvolution': evaluates a metric at each cabal-touching commit
in the given range.  When the range contains more than 10 commits, emits
progress lines to the supplied 'Handle' (typically stderr).

STUB: returns 'Right []' and emits no output.  Real implementation required for
SC-003 (evolution-series output) and SC-011/SC-012 (progress gating).
-}
withEvolutionIO ::
    Handle ->
    GitOps IO ->
    EvolutionRange ->
    (Rev -> IO (Either AppError a)) ->
    IO (Either AppError [EvolutionPoint a])
withEvolutionIO _h _ops _range _f = pure (Right [])
