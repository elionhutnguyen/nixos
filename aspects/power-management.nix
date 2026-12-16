# aspects/power-management.nix
# Aspect: Power profiles daemon, UPower & lid-switch logind policy
_: {
  den.aspects.power-management.nixos = {
    services = {
      power-profiles-daemon.enable = true;
      upower.enable = true;

      logind.settings.Login = {
        HandleLidSwitch = "suspend";
        HandleLidSwitchExternalPower = "ignore";
        HandleLidSwitchDocked = "ignore";
      };
    };
  };
}
