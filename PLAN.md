# Moving the hifi streamer to NixOS: plan and status

Written 2026-11-30, to pick the work up again later. Nothing here has been built into an image or
run on the Pi yet.

## Goal

Describe the whole Raspberry Pi 4 hifi streamer in Nix, so it can be rebuilt from a flake instead of
by hand from `notes.md`: AirPlay and Spotify Connect into the I2S DAC, and the OLED display. Not
kept: Bluetooth.

## How the work is split

The project repo owns the program, and `nix-config` owns the machine, as for `myc-scores`.

- **This repo (`rpi-hifi`)**: `flake.nix`, `module.nix` (`services.hifi-display`),
  `hifi-display/package.nix`, a dev shell. The display program reads the audio source it measures
  from `HIFI_MONITOR_SOURCE`.
- **`nix-config`** (`~/personal/repos/nix-config`): `hosts/hifi/default.nix` (everything about the
  Pi), the `hifi` host and the `hifi-image` package in `flake.nix`, aarch64 emulation in
  `hosts/dkz-laptop/default.nix`, and a README row.

## What is done

- `hifi-display` builds with Nix (checked natively on x86_64; the aarch64 build is not tried).
  The two git dependencies, `profont` and `ssd1306`, have their `outputHashes` in `package.nix`.
- `nix-config`'s `hosts/hifi` evaluates, and so does the laptop's config with the new inputs.
  - Pi 4 hardware via `nixos-hardware`, built as an SD image (`sd-image-aarch64`).
  - ssh by key only, user `app`; sudo needs no password and `app` is a trusted nix user, so
    `nixos-rebuild --target-host` works.
  - I2C bus 1 at 400 kHz (`hardware.raspberry-pi."4".i2c1`).
  - DAC: a **Raspberry Pi DAC Pro** (PCM512x), overlay `rpi-dacpro`. The overlay exists in the
    kernel tag in use (`stable_20261127`). It turns on I2S and the codec, so `dtparam=i2s=on`
    from the old notes is not needed.
  - PipeWire, system-wide, with the PulseAudio protocol on `/run/pulse/native`. That socket belongs
    to the group `pipewire`.
  - AirPlay: `services.shairport-sync`, over the Pulse protocol.
  - Spotify Connect: a `librespot` unit, 320 kbps (Premium), volume 60, autoplay off, fixed
    zeroconf port 5354. Its output format is still the default, S16 (see "Clipping indicator").
  - The display service, with `monitorSource` set to the name from the old install.
- Wifi is written but switched off (`wifiReady = false`), see below.

## What is not done

1. **The Pi kernel has not been built, and building it is slow.** It comes from `nixos-hardware`,
   and cache.nixos.org does not have it. With the laptop emulating aarch64 (QEMU) that is many hours
   (not timed), and any change to the compiler or tools it is built with rebuilds it. Options, with
   my recommendation first:
   1. **Cross-compile just the kernel** on the laptop (`pkgsCross`), for minutes rather than hours.
      Same kernel, same overlay. Needs some Nix, and may hit cross-build snags. Not tried.
   2. **Build it under emulation once**, overnight, and keep the result (a binary cache, or
      `nix copy`). Simple, but every kernel-affecting update repeats it.
   3. **Mainline aarch64 kernel**, from the cache. No build, but `rpi-dacpro` refers to device-tree
      labels the mainline Pi 4 tree does not have, so the DAC overlay would have to be rewritten and
      tested on hardware. Riskiest for the audio.
   - Also possible with 1 or 2: a separate, rarely updated nixpkgs input for this host, so the
     kernel is rebuilt only when chosen.
2. **Nothing is verified on the Pi.**
   - That `rpi-dacpro.dtbo` ends up at `dtbs/overlays/rpi-dacpro.dtbo` in the kernel's output,
     where the config looks for it.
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
5. **Housekeeping, before anything is committed in `nix-config`:**
   - `nix-config/flake.nix` points `rpi-hifi` at a temporary local clone
     (`git+file:///tmp/...?ref=nixos`), and so does `flake.lock`. Push this repo, switch the input to
     `git+ssh://git@github.com/timbod7/rpi-hifi`, and run `nix flake update rpi-hifi`.
   - The `nix-config` changes are uncommitted: `flake.nix`, `flake.lock`, `README.md`,
     `hosts/dkz-laptop/default.nix`, and the new `hosts/hifi/default.nix`.
   - The old wifi password and a password hash are still in this repo's git history (earlier
     versions of `notes.md`). Rotate the wifi password if the repo is ever shared.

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

1. Decide the kernel option above, and try it with the kernel alone before the whole image:
   `nix build .#nixosConfigurations.hifi.config.boot.kernelPackages.kernel` in `nix-config`.
2. Build the image: `nix build .#hifi-image`. Use a **spare SD card** and keep the current one
   untouched as the fallback. Check the device with `lsblk` before `dd`.
3. First boot over ethernet. Check `aplay -l` (the DAC), `i2cdetect -y 1` (`3c`, the display),
   and `systemctl status shairport-sync librespot hifi-display`.
4. Fix the monitor source name if needed, then do the wifi steps (3 above).
5. Test AirPlay from the iPhone, Spotify Connect, and that the level bars move.
6. Once it works: update `notes.md` and the `nix-config` README if anything differs from them.

## Where the choices came from

- PipeWire, not PulseAudio or plain ALSA: it keeps the display's `libpulse` code and the monitor
  source working unchanged, and does the mixing, so the two players can share the DAC.
- System-wide PipeWire: nobody is logged in on the Pi. NixOS advises against it for desktops, and
  it is the part most likely to need changing.
- `librespot` and `shairport-sync`, not raspotify and the rpi-audio-receiver scripts: raspotify is
  not in nixpkgs.
- Pi 4 is aarch64 on NixOS, so `Cross.toml` (the 32-bit armv7 target of the old setup) is gone.
