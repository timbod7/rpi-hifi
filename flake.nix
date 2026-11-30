{
  description = "rpi-hifi: the hifi-display OLED program for a Raspberry Pi hifi streamer, as a package and a NixOS module";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      # The Pi is aarch64; x86_64 is for building and `cargo check` on a laptop.
      forAllSystems = f: nixpkgs.lib.genAttrs [ "x86_64-linux" "aarch64-linux" ]
        (system: f nixpkgs.legacyPackages.${system});
    in
    {
      packages = forAllSystems (pkgs: rec {
        hifi-display = pkgs.callPackage ./hifi-display/package.nix { };
        default = hifi-display;
      });

      # services.hifi-display; see ./module.nix. The wiring of the Pi itself (audio, wifi, the
      # DAC) is not here but in the NixOS config that imports this.
      nixosModules.default = import ./module.nix self;

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = with pkgs; [ cargo rustc clippy rust-analyzer pkg-config libpulseaudio ];
        };
      });
    };
}
