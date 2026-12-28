# users/elio.nix
# User Entity: Personal identity & composed workspace aspects
{ den, ... }:
let
  user = {
    name = "elionhutnguyen";
    email = "elio.nhutnguyen@gmail.com";
  };
in
{
  den.aspects.elio = {
    user.openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIO03DgGdqhqwUPXMs806wLc53WEC7Wbe6ixNXDdgBGdm elionhutnguyen"
    ];

    homeManager.programs = {
      git.settings = { inherit user; };
    };

    includes = with den.aspects; [
      dev
      cli-tools
      ai
    ];
  };
}
