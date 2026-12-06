{ nhModules, pkgs, ... }:
{
  imports = [
    "${nhModules}/common"
    "${nhModules}/programs/rex"
  ];

  programs.home-manager.enable = true;

  xdg.configFile."rex/init.lua".force = true;

  # Credentials come from the pod's IRSA role (FomillerRexS3Access).
  home.packages = [ pkgs.sccache pkgs.gcc ];
  home.sessionVariables = {
    RUSTC_WRAPPER = "sccache";
    SCCACHE_BUCKET = "fomiller-dev-homelab-sccache";
    SCCACHE_REGION = "us-east-1";
  };

  home.stateVersion = "25.05";
}
