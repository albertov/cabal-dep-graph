{ project, treefmt, system }:

let
  flake = project.flake {};
  checks = flake.checks // {
    formatting = treefmt.lib.mkWrapper system {
      projectRootFile = "flake.nix";
      programs.nixpkgs-fmt.enable = true;
      programs.fourmolu.enable = true;
      programs.hlint.enable = true;
    };
  };
in
  checks
