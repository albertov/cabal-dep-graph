_pkgs: {
  projectRootFile = "flake.nix";
  # Exclude test fixture .cabal files that intentionally lack required fields.
  settings.global.excludes = [ "src/*.cabal" ];
  programs.nixpkgs-fmt.enable = true;
  programs.deadnix.enable = true;
  programs.fourmolu.enable = true;
  programs.hlint.enable = true;
}
