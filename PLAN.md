# Moving the hifi streamer to NixOS: plan and status

Written 2026-11-30, updated 2026-12-04, to pick the work up again later. Nothing here has been run on
the Pi yet. The SD image was being built on the laptop when this was updated.

## Goal

Describe the whole Raspberry Pi 4 hifi streamer in Nix, so it can be rebuilt from a flake instead of
by hand from `notes.md`: AirPlay and Spotify Connect into the I2S DAC, and the OLED display. Not
kept: Bluetooth.

## How the work is split

The project repo owns the program, and `nix-config` owns the machine, as for `myc-scores`.

- **This repo (`rpi-hifi`)**: `flake.nix`, `module.nix` (`services.hifi-display`),
  `hifi-display/package.nix`, a dev shell. The display program reads the audio source it measures
  from `HIFI_MONITOR_SOURCE`.
- **`nix-config`** (`~/personal/repos/nix-config`, branch `rpi-hifi`, rebased on `main`):
  `hosts/hifi/default.nix` (everything about the Pi), the `hifi` host and the `hifi-image` package in
  `flake.nix`, aarch64 emulation in `hosts/dkz-laptop/default.nix`, and a README row.

## What is done

- `hifi-display` builds with Nix (checked natively on x86_64; the aarch64 build is not tried).
  The two git dependencies, `profont` and `ssd1306`, have their `outputHashes` in `package.nix`.
- `nix-config`'s `hosts/hifi` evaluates, and so does the laptop's config with the new inputs.
  - Pi 4 kernel, firmware and u-boot from [`nixos-raspberrypi`](https://github.com/nvmd/nixos-raspberrypi),
    built as an SD image with its `sd-image` module. Its Cachix cache
    (`nixos-raspberrypi.cachix.org`, set in that flake's `nixConfig`) has the kernel, so it is fetched,
    not built; see "The kernel" below.
  - ssh by key only, user `app`; sudo needs no password and `app` is a trusted nix user, so
    `nixos-rebuild --target-host` works.
  - I2C bus 1 at 400 kHz, as `dtparam`s in `config.txt` (`hardware.raspberry-pi.config.all`).
  - DAC: a **Raspberry Pi DAC Pro** (PCM512x), overlay `rpi-dacpro`, enabled in `config.txt` for the
    firmware to load, as Raspberry Pi OS does. The overlay is in the cached kernel
    (`dtbs/overlays/rpi-dacpro.dtbo`, checked). It turns on I2S and the codec, so `dtparam=i2s=on`
    from the old notes is not needed.
  - PipeWire, system-wide, with the PulseAudio protocol on `/run/pulse/native`. That socket belongs
    to the group `pipewire`.
  - AirPlay: `services.shairport-sync`, over the Pulse protocol.
  - Spotify Connect: a `librespot` unit, 320 kbps (Premium), volume 60, autoplay off, fixed
    zeroconf port 5354. Its output format is still the default, S16 (see "Clipping indicator").
  - The display service, with `monitorSource` set to the name from the old install.
- Wifi is written but switched off (`wifiReady = false`), see below.

## What is not done

1. **The first build.** `nix build .#hifi-image` on the laptop, with `--accept-flake-config` (or as a
   trusted nix user) so the nixos-raspberrypi cache is used. `hifi-display` is Rust and is built
   locally under QEMU; everything else should be fetched. Not yet known: how long that takes.
2. **Nothing is verified on the Pi.**
   - That the firmware loads `rpi-dacpro` from `config.txt` through u-boot: `aplay -l` should show
     the DAC.
   - That the system-wide PipeWire gives AirPlay, Spotify and the display one shared server. If
     the three service users fight over the socket, fall back to a user-session PipeWire with
     lingering, for one user running all three.
   - That PipeWire's name for the DAC's monitor matches `monitorSource`, which is the old
     PulseAudio name. Check with
     `PULSE_SERVER=unix:/run/pulse/native pactl list short sources`.
3. **Wifi.** The password is a sops secret and the Pi can only decrypt it with its own ssh host key,
   which it has only after its first boot. So: first boot on ethernet, add the key to
   `nix-config/.sops.yaml`, create `secrets/hifi.yaml` with `wifi/psk`, set `wifiReady = true` in
   `hosts/hifi/default.nix`, deploy.
4. **Volume boost.** The old install ran `pactl -- set-sink-volume 1 175%`. On NixOS that is a
   WirePlumber rule once the sink's name is known. The DAC overlay also has a `24db_digital_gain`
   parameter that lets the codec's own volume go above 0 dB, which may be the cleaner fix, but the
   overlay mechanism used here does not take parameters.
5. **Housekeeping.**
   - The `rpi-hifi` input in `nix-config` is `github:timbod7/rpi-hifi/nixos`, and the changes are
     committed on `nix-config`'s `rpi-hifi` branch. Not yet merged into `main`.
   - The old wifi password and a password hash are still in this repo's git history (earlier
     versions of `notes.md`). Rotate the wifi password if the repo is ever shared.
   - `nixos-raspberrypi`'s nixpkgs is not made to follow `nix-config`'s: the cache holds the kernel
     built against the nixpkgs it locks (nixos-26.05). The hifi host therefore runs 26.05
     (`stateVersion` is `26.05`), not unstable. Making it follow ours would rebuild the kernel.
     `nix flake update nixos-raspberrypi` is what moves the kernel, and it needs the cache to have
     been updated too.

## The kernel

The Pi kernel is the vendor tree (6.18.64 at the time), not mainline, from `nixos-raspberrypi`. The
kernel path in the `hifi` config is the same store path as in its cache (checked 2026-12-04 against
the narinfo on Cachix, for both the `out` and `modules` outputs). Options considered, and why not:
cross-compiling it ourselves, or building it under QEMU, were the fallbacks if no cache had it; the
mainline kernel was rejected because `rpi-dacpro` needs device-tree labels it does not have.

## Clipping indicator (planned, not implemented)

The concern is clipping in the audio. The idea: librespot sends F32 samples to PipeWire, the display
reads them as F32, and the display flags any sample that reaches full scale.

**Why F32 is needed.** Checked in the librespot 0.8.0 source (the version nixpkgs has):
- Internally librespot works in 64-bit floats (`f64`): decoder output, volume, normalisation and
  dithering. The format conversion takes `&[f64]`.
- With the default `--format S16`, the last step saturates each sample at full scale, so a loud
  decoded peak is clipped inside librespot, before PipeWire or the display can see it. This is what
  the host config does today.
- With `--format F32` the PulseAudio backend opens a `FLOAT32NE` stream, and the last step is a plain
  `as f32` cast with no clamping, so a sample above 1.0 reaches PipeWire above 1.0. (The backend's
  "F64 becomes F32" case applies only to `--format F64`, which would not be used.)

**What to change.**
1. `nix-config`, `hosts/hifi/default.nix`: add `"--format" "F32"` to the librespot `ExecStart`.
2. This repo, `hifi-display/src/audio.rs`: `AudioView` already records as `FLOAT32NE`, 2 channels at
   44.1 kHz, but `read_average` returns only the mean absolute level per block (8820 samples, 0.2 s).
   Also track the peak magnitude per block, and optionally how many samples are at or above 1.0, so
   a single peak can be told from sustained clipping.
3. `hifi-display/src/main.rs` and `display.rs`: draw a "CLIP" marker, or invert a bar, when the
   peak reaches 1.0, and hold it for a second or two so a short peak is still visible. The layout
   today is the clock and CPU at the top and the two level bars at y=27 and y=47 on the 128x64 screen.

**Caveats, to check on the Pi.**
- **Where the monitor taps.** The display reads the output's monitor source. In PulseAudio the
  monitor is taken after the sink's volume, so it includes any volume boost. Whether PipeWire does the
  same is not verified. Check by watching the meter while changing the sink volume. The meter only
  measures the right place if the monitor is after the volume.
- **Where the real clip happens.** PipeWire mixes in float and clips when it converts to the DAC's
  integer format. Anything the display can't see: inter-sample peaks that reconstruct above full scale
  in the DAC's filter, and clipping in the amplifier after the DAC.
- **AirPlay.** shairport-sync's own output format is probably S16 (not checked), so its overs are
  clipped before the meter. Changing that is a `shairport-sync` setting still to be looked up.
- **The old volume boost.** The previous install raised the sink to 175% with `pactl` because the
  level was too low. That gain makes clipping more likely, so the meter is the way to decide whether
  it is safe. The alternatives are the DAC overlay's `24db_digital_gain`, or librespot's volume
  normalisation, whose limiter reduces gain to avoid clipping.

## Picking it up again

1. Check the kernel is fetched, not built: `nix build --dry-run --accept-flake-config
   .#hifi-image` in `nix-config` should not list `linux_rpi-bcm2711` among the derivations to build.
2. Build the image: `nix build .#hifi-image`. Use a **spare SD card** and keep the current one
   untouched as the fallback. Check the device with `lsblk` before `dd`.
3. First boot over ethernet. Check `aplay -l` (the DAC), `i2cdetect -y 1` (`3c`, the display),
   and `systemctl status shairport-sync librespot hifi-display`.
4. Fix the monitor source name if needed, then do the wifi steps (3 above).
5. Test AirPlay from the iPhone, Spotify Connect, and that the level bars move.
6. Once it works: update `notes.md` and the `nix-config` README if anything differs from them.

## Where the choices came from

- `nixos-raspberrypi`, not `nixos-hardware`: it has a binary cache with the Pi kernel, where
  `nixos-hardware`'s kernel would have been hours under emulation. It also drives the firmware
  `config.txt` and u-boot.
- PipeWire, not PulseAudio or plain ALSA: it keeps the display's `libpulse` code and the monitor
  source working unchanged, and does the mixing, so the two players can share the DAC.
- System-wide PipeWire: nobody is logged in on the Pi. NixOS advises against it for desktops, and
  it is the part most likely to need changing.
- `librespot` and `shairport-sync`, not raspotify and the rpi-audio-receiver scripts: raspotify is
  not in nixpkgs.
- Pi 4 is aarch64 on NixOS, so `Cross.toml` (the 32-bit armv7 target of the old setup) is gone.
