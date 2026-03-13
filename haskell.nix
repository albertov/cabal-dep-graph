{ pkgs }:

let
  project = pkgs.haskell-nix.cabalProject' {
    src = pkgs.haskell-nix.cleanSourceHaskell {
      src = ./.;
      name = "cabal-dep-graph-src";
    };
    compiler-nix-name = "ghc966";
    modules = [
      {
        # GRAPH_CONSTRUCTION-NFR-001: the git-integration tests (listFiles,
        # readFile, mergeBase) require a real git repository at test time.
        # We add git to the build tools and initialise a minimal repo in
        # preCheck so that git commands succeed inside the Nix sandbox.
        packages.cabal-dep-graph.components.tests.cabal-dep-graph-test = {
          build-tools = [ pkgs.git ];
          preCheck = ''
            export HOME=$(mktemp -d)
            git config --global user.email "ci@localhost"
            git config --global user.name "CI"
            git init
            git add -A
            git commit -m "initial"
            git commit --allow-empty -m "parent"
          '';
        };
      }
    ];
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
