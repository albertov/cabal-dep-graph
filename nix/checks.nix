{ project, treefmt, pkgs, self }:

let
  flake = project.flake { };
  treefmtEval = treefmt.lib.evalModule pkgs {
    projectRootFile = "flake.nix";
    programs.nixpkgs-fmt.enable = true;
  };
  checks = flake.checks // {
    formatting = treefmtEval.config.build.check self;
  };
in
checks
