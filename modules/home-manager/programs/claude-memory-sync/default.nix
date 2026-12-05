{
  pkgs,
  lib,
  userConfig,
  ...
}:
let
  cfg = userConfig.claudeMemory;
in
{
  home.packages = lib.optionals (cfg.bucket != null) [
    (pkgs.writeShellApplication {
      name = "claude-memory-sync";
      runtimeInputs = with pkgs; [
        awscli2
        coreutils
        findutils
        gnused
        git
        jq
      ];
      text =
        lib.replaceStrings
          [ "@bucket@" "@profile@" ]
          [
            cfg.bucket
            (if cfg.awsProfile == null then "" else cfg.awsProfile)
          ]
          (builtins.readFile ./claude-memory-sync.sh);
    })
  ];
}
