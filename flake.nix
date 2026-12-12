{
  description = "ITC Union application and member management system";
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    # sqlx-cli 0.9 (matching orca's sqlx) is only in unstable so far
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
    crane.url = "github:ipetkov/crane";
    rust-overlay.url = "github:oxalica/rust-overlay";
    rust-overlay.inputs.nixpkgs.follows = "nixpkgs";
    advisory-db.url = "github:rustsec/advisory-db";
    advisory-db.flake = false;
  };

  outputs =
    {
      nixpkgs,
      nixpkgs-unstable,
      flake-utils,
      crane,
      rust-overlay,
      advisory-db,
      ...
    }:
    flake-utils.lib.eachDefaultSystem (
      system:
      let
        pkgs = import nixpkgs {
          inherit system;
          overlays = [ rust-overlay.overlays.default ];
        };

        orca-stuff =
          let
            tex = with pkgs; import ./orca/latex { inherit texlive; };
            rustToolchain = pkgs.rust-bin.stable.latest.default.override {
              extensions = [ "rust-src" ]; # RustRover wants stdlib sources
            };
            craneLib = (crane.mkLib pkgs).overrideToolchain rustToolchain;
            buildInputs = with pkgs; [
              tex
              openssl
              pkg-config
              craneLib.rustc
              craneLib.cargo
            ];

            orcaPkgs = pkgs.callPackage ./orca {
              inherit craneLib;
              inherit advisory-db;
              rustPlatform = pkgs.makeRustPlatform {
                cargo = pkgs.rust-bin.stable.latest.minimal;
                rustc = pkgs.rust-bin.stable.latest.minimal;
              };
            };
          in
          {
            devShell =
              with pkgs;
              mkShell {
                name = "ict-union-orca-dev-env";
                inherit buildInputs;
                packages = [
                  rust-analyzer
                  nixpkgs-unstable.legacyPackages.${system}.sqlx-cli
                ];
                OSFONTDIR = "${pkgs.ibm-plex}/share/fonts/opentype";
              };
            package = orcaPkgs.orca;
            package-min = orcaPkgs.orca-min.overrideAttrs {
              buildFeatures = [ "proxy-support" ];
              doCheck = false;
            };
            checks = {
              inherit (orcaPkgs)
                orca
                orca-clippy
                orca-fmt
                orca-audit
                ;
            };
          };
        gray-whale-stuff =
          let
            buildInputs = with pkgs; [
              refinery-cli
            ];
          in
          {
            devShell =
              with pkgs;
              mkShell {
                name = "ict-union-gray-whale-dev";
                inherit buildInputs;
              };
            package = pkgs.callPackage ./gray-whale { };
          };
        melon-head-stuff =
          let
            buildInputs = with pkgs; [ nodejs_24 ];
            config = builtins.fromJSON (builtins.readFile ./melon-head/config.example.json);
          in
          {
            devShell =
              with pkgs;
              mkShell {
                name = "ict-union-melon-head-dev";
                inherit buildInputs;
                # Browsers downloaded by `npx playwright install` don't run on NixOS.
                # @playwright/test in package.json must match playwright-driver's version.
                PLAYWRIGHT_BROWSERS_PATH = "${playwright-driver.browsers}";
                PLAYWRIGHT_SKIP_VALIDATE_HOST_REQUIREMENTS = "true";
              };
            package = pkgs.callPackage ./melon-head { inherit config; };
          };
        members-panel-stuff =
          let
            buildInputs = with pkgs; [ nodejs_24 ];
            config = builtins.fromJSON (builtins.readFile ./members-panel/config.example.json);
          in
          {
            devShell =
              with pkgs;
              mkShell {
                name = "ict-union-members-panel-dev";
                inherit buildInputs;
              };
            package = pkgs.callPackage ./members-panel { inherit config; };
          };
      in
      {
        devShells = {
          orca = orca-stuff.devShell;
          gray-whale = gray-whale-stuff.devShell;
          melon-head = melon-head-stuff.devShell;
          members-panel = members-panel-stuff.devShell;
          default = pkgs.mkShell {
            packages = with pkgs; [
              refinery-cli
              gnumake
              postgresql_15
              docker
              python3
              wl-clipboard
              nixd
              jq
            ];
          };
        };

        packages = {
          orca = orca-stuff.package;
          orca-min = orca-stuff.package-min;
          gray-whale = gray-whale-stuff.package;
          melon-head = melon-head-stuff.package;
          members-panel = members-panel-stuff.package;
        };

        checks = orca-stuff.checks;
      }
    );
}