# services.hifi-display: runs the OLED program as a system service.
#
# It needs two things from the machine, which this module does not set up: an I2C bus with the
# display on it (hardware.i2c, plus the overlay that turns the bus on), and a PulseAudio-protocol
# server to measure, which on the Pi is PipeWire running system-wide with pulse.enable.
self:

{ config, lib, pkgs, ... }:

let
  cfg = config.services.hifi-display;
in
{
  options.services.hifi-display = {
    enable = lib.mkEnableOption "the hifi OLED display (clock, CPU and audio levels)";

    package = lib.mkOption {
      type = lib.types.package;
      default = self.packages.${pkgs.stdenv.hostPlatform.system}.hifi-display;
      defaultText = lib.literalMD "this flake's `hifi-display`";
      description = "The hifi-display package.";
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "hifi-display";
      description = "The system user it runs as. Created if it is the default.";
    };

    monitorSource = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "alsa_output.platform-soc_sound.stereo-fallback.monitor";
      description = ''
        The audio source whose level is shown: the monitor of the output the music goes to
        (`pactl list short sources` lists them). Null leaves the program's own default.
      '';
    };

    pulseServer = lib.mkOption {
      type = lib.types.str;
      default = "unix:/run/pulse/native";
      description = ''
        The PulseAudio-protocol server to connect to. The default is where a system-wide PipeWire
        puts its socket, and only the group `pipewire` can open it.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    hardware.i2c.enable = true;

    users.users = lib.mkIf (cfg.user == "hifi-display") {
      hifi-display = {
        isSystemUser = true;
        group = "hifi-display";
        extraGroups = [ "i2c" "audio" "pipewire" ];
      };
    };
    users.groups = lib.mkIf (cfg.user == "hifi-display") { hifi-display = { }; };

    systemd.services.hifi-display = {
      description = "Hifi i2c display driver";
      wantedBy = [ "multi-user.target" ];
      after = [ "pipewire-pulse.socket" ];
      wants = [ "pipewire-pulse.socket" ];

      environment = {
        PULSE_SERVER = cfg.pulseServer;
      } // lib.optionalAttrs (cfg.monitorSource != null) {
        HIFI_MONITOR_SOURCE = cfg.monitorSource;
      };

      serviceConfig = {
        ExecStart = lib.getExe cfg.package;
        User = cfg.user;
        Restart = "always";
        RestartSec = 1;
      };
      # No limit on restarts: the display should come back whenever the audio server does.
      unitConfig.StartLimitIntervalSec = 0;
    };
  };
}
