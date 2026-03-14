{-# OPTIONS_GHC -Wno-redundant-constraints #-}

module CabalDepGraph.Evolution (withEvolution) where

import CabalDepGraph.Build (GraphBuildResult (..), buildGraphAtRev)
import CabalDepGraph.Git (GitOps (..))
import CabalDepGraph.Graph (DepGraph)
import CabalDepGraph.Types (
    AppError (GitError),
    EvolutionPoint (..),
    EvolutionRange (..),
    mkRev,
    unCommitSHA,
 )
import Data.Bifunctor (first)
import qualified Data.Text as T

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
