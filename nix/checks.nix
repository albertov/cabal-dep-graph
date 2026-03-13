{ project, treefmtEval, pkgs, self }:

let
  flake = project.flake { };
  checks = flake.checks // {
    formatting = treefmtEval.config.build.check self;
  };
in
checks
