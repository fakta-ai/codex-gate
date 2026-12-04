{
  description = "A GitHub Action that sets a commit status once Codex has reviewed a pull request's latest commit";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs =
    { self, nixpkgs, ... }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];
      forAll = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      tools = pkgs: [
        pkgs.bash
        pkgs.jq
        pkgs.shellcheck
        pkgs.actionlint
      ];
    in
    {
      devShells = forAll (pkgs: {
        default = pkgs.mkShell { packages = tools pkgs; };
      });

      # the tests, shellcheck and actionlint, as CI runs them
      checks = forAll (pkgs: {
        default = pkgs.runCommand "codex-gate-check" { nativeBuildInputs = tools pkgs; } ''
          cp -r ${self} src
          chmod -R u+w src
          cd src
          patchShebangs status tests/run.sh
          shellcheck status tests/run.sh
          actionlint -shellcheck= .github/workflows/*.yml
          bash tests/run.sh
          touch $out
        '';
      });
    };
}
