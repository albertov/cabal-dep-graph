{-# OPTIONS_GHC -Wno-redundant-constraints #-}
module CabalDepGraph.Evolution (withEvolution) where

import CabalDepGraph.Git (GitOps)
import CabalDepGraph.Graph (DepGraph)
import CabalDepGraph.Types (AppError, EvolutionPoint, EvolutionRange)

-- | EVOLUTION_MODE-FR-002 / EVOLUTION_MODE-FR-003
withEvolution ::
    (Show e) =>
    GitOps (Either e) ->
    EvolutionRange ->
    (DepGraph -> a) ->
    Either AppError [EvolutionPoint a]
withEvolution _ops _range _metric =
    error "withEvolution: not implemented"
