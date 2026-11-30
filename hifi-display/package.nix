{ lib, rustPlatform, pkg-config, libpulseaudio }:

rustPlatform.buildRustPackage {
  pname = "hifi-display";
  version = "0.1.0";

  src = lib.cleanSource ./.;

  cargoLock = {
    lockFile = ./Cargo.lock;
    # The two dependencies taken from git, which Cargo.lock names by crate and version.
    outputHashes = {
      "profont-0.6.1" = "sha256-nfZY+7MJraQ2igTBZmrDcRliC5SDHvGeiToW5fkRSSU=";
      "ssd1306-0.7.1" = "sha256-oRaQ3cN6s/ePoD/NnePKAQVFr3O0wGhYacOL+O9i4lw=";
    };
  };

  nativeBuildInputs = [ pkg-config ];
  buildInputs = [ libpulseaudio ];

  meta.mainProgram = "hifi-display";
}
