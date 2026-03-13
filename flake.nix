{
  description = "cabal-dep-graph — dependency graph analysis for Cabal projects";

  inputs = {
    haskell-nix = {
      url = "github:input-output-hk/haskell.nix";
    };
    # Explicitly pinned to nixpkgs 25.11.
    nixpkgs.follows = "haskell-nix/nixpkgs-2511";
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, haskell-nix, treefmt-nix, ... }:
    let
      supportedSystems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
      forAllSystems = nixpkgs.lib.genAttrs supportedSystems;

      # haskell.nix bootstrap.nix:840 requires ghc943/ghc944/ghc945 to exist
      # as explicit attributes, but nixpkgs 25.11 only ships ghc94 (≡ 9.4.8)
      # and ghc948. This shim overlay aliases the missing attrs to ghc94 so the
      # bootstrap resolver finds a usable stage-0 compiler.
      bootstrapShim = _final: prev: {
        haskell = prev.haskell // {
          compiler = prev.haskell.compiler // {
            ghc945 = prev.haskell.compiler.ghc94;
            ghc944 = prev.haskell.compiler.ghc94;
            ghc943 = prev.haskell.compiler.ghc94;
          };
        };
      };

      mkPkgs = system: import nixpkgs {
        inherit system;
        overlays = [ bootstrapShim haskell-nix.overlay ];
        inherit (haskell-nix) config;
      };
    in
    {
      devShells = forAllSystems (system:
        let
          pkgs = mkPkgs system;
          project = import ./haskell.nix { inherit pkgs; };
          shell = import ./nix/devshell.nix { inherit project; };
        in
        {
          default = shell;
        }
      );

      checks = forAllSystems (system:
        let
          pkgs = mkPkgs system;
          treefmtEval = treefmt-nix.lib.evalModule pkgs (import ./nix/treefmt.nix pkgs);
          project = import ./haskell.nix { inherit pkgs; };
          checks = import ./nix/checks.nix {
            inherit project pkgs self treefmtEval;
          };
        in
        checks
      );

      packages = forAllSystems (system:
        let
          pkgs = mkPkgs system;
          project = import ./haskell.nix { inherit pkgs; };
          flake = project.flake { };
        in
        flake.packages // {
          default = flake.packages."cabal-dep-graph:exe:cabal-dep-graph" or (builtins.head (builtins.attrValues flake.packages));
        }
      );

      formatter = forAllSystems (system:
        let
          pkgs = mkPkgs system;
          treefmtEval = treefmt-nix.lib.evalModule pkgs (import ./nix/treefmt.nix pkgs);
        in
        treefmtEval.config.build.wrapper
      );
    };

  nixConfig = {
    extra-substituters = [ "https://cache.iog.io" ];
    extra-trusted-public-keys = [ "hydra.iohk.io:f/Ea+s+dFdN+3Y/G+FDgSq+a5NEWhJGzdjvKNGv0/EQ=" ];
  };
}
