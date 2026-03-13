{ pkgs }:

let
  project = pkgs.haskell-nix.cabalProject' {
    src = pkgs.haskell-nix.cleanSourceHaskell {
      src = ./.;
      name = "cabal-dep-graph-src";
    };
    compiler-nix-name = "ghc966";
    shell = {
      tools = {
        cabal = "latest";
        hlint = "latest";
        fourmolu = "latest";
        ghcid = "latest";
      };
    };
  };
in
  project
