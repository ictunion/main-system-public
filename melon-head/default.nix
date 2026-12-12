{ lib
, buildNpmPackage
, nodejs
, python312
, config
}:
let
  config-json = builtins.toJSON config;
in
buildNpmPackage {
  name = "ict-union-melon-head";
  nativeBuildInputs = [
    nodejs
    python312
  ];
  # The app plus ../shared (ReScript modules shared with the other frontend),
  # without local build output, which `nix-build` would otherwise pick up.
  src = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.difference
      (lib.fileset.unions [ ./. ../shared ])
      (lib.fileset.unions [
        (lib.fileset.maybeMissing ./node_modules)
        (lib.fileset.maybeMissing ./lib)
        (lib.fileset.maybeMissing ./dist)
        (lib.fileset.maybeMissing ./config.json)
        (lib.fileset.maybeMissing ./result)
        (lib.fileset.fileFilter (f: lib.hasSuffix ".bs.js" f.name) ./.)
        (lib.fileset.fileFilter (f: lib.hasSuffix ".bs.js" f.name) ../shared)
      ]);
  };
  sourceRoot = "source/melon-head";
  # Unpack makes only sourceRoot writable; rescript writes .bs.js into ../shared too.
  postUnpack = ''
    chmod -R u+w "$sourceRoot/../shared"
  '';
  npmDepsHash = "sha256-b+zjO0U7TIRjbVM95wMNtj2Rr/a4S9Ure84z2YeMDSc=";

  configurePhase = ''
    echo '${config-json}' > config.json
  '';

  buildPhase = ''
    npm run build
  '';

  checkPhase = ''
    npx rescript format --check
  '';

  installPhase = ''
    mkdir -p $out/var/www
    cp -r dist/* $out/var/www
  '';
}
