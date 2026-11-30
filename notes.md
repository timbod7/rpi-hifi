# rpi-hifi

A Raspberry Pi 4 hifi streamer: AirPlay and Spotify Connect into an I2S DAC, with a small OLED
showing the time, CPU load and the left and right output levels.

The machine itself is described in the NixOS config in `nix-config` (`hosts/hifi`): the operating
system, wifi, audio (PipeWire, shairport-sync, librespot), and the DAC. Nothing in this repo needs
doing by hand on the Pi. This repo has the program that drives the display, as a flake with a
package (`hifi-display`) and a NixOS module (`services.hifi-display`), and the case.

```
nix develop            # cargo, rustc, libpulse for hacking on hifi-display
nix build .#hifi-display
```

`HIFI_MONITOR_SOURCE` names the PulseAudio source to measure (the monitor of the output the music
goes to; `pactl list short sources` lists them). The module sets it from
`services.hifi-display.monitorSource`.

## Hardware

- Raspberry Pi 4, with an I2S DAC. I2S is on and the on-board audio is off.
- The I2C bus runs at 400 kHz (`i2c_arm_baudrate=400000`) so the display refreshes fast enough.
- SSD1306 OLED, 128x64, on I2C bus 1 at address `0x3c`.

### Wiring the display

```
OLED Pin     Fn      GPIO Pin
-----------------------------
1            VCC     1
2            GND     6
3            SCL     5
4            SDA     3
```

`i2cdetect -y 1` shows `3c` once it is wired (`UU` at `0x44` is a device a kernel driver has claimed,
not the display):

```
     0  1  2  3  4  5  6  7  8  9  a  b  c  d  e  f
30: -- -- -- -- -- -- -- -- -- -- -- -- 3c -- -- -- 
40: -- -- -- -- -- -- -- -- -- -- -- -- UU -- -- -- 
```

## Notes from the Raspberry Pi OS setup

How it ran before NixOS, kept because it explains the settings:

- Streaming was `rpi-audio-receiver` (shairport-sync for AirPlay, raspotify for Spotify Connect)
  over PulseAudio.
- The Spotify level was too low, so the sink volume was raised: `pactl -- set-sink-volume 1 175%`.
- Spotify should not start at full volume, so `LIBRESPOT_INITIAL_VOLUME="60"`, and
  `LIBRESPOT_AUTOPLAY="off"`.
- It is easy to confuse the two ways of playing from an iPhone: AirPlay and Spotify Connect are
  separate services (shairport-sync and raspotify), with separate logs.
- `librespot --onevent <script>` runs a script when the track changes, which would let the display
  show the track.
