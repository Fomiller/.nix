{ nhModules, ... }:
{
  imports = [
    "${nhModules}/common"
  ];

  programs.home-manager.enable = true;

  xdg.configFile."rex/init.lua" = {
    force = true;
    source = ./rex-init.lua;
  };

  home.stateVersion = "25.05";
}
