pkgs: {
    projectRootFile = "flake.nix";
    programs.nixpkgs-fmt.enable = true;
    programs.deadnix.enable = true;
    programs.fourmolu.enable = true;
    programs.hlint.enable = true;
}
