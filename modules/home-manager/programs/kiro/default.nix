{
  config,
  lib,
  userConfig,
  ...
}:
let
  mcpServers = import ../mcp-servers.nix { inherit config lib userConfig; };
in
{
  home.file.".kiro/settings/mcp.json" = {
    text = builtins.toJSON { inherit mcpServers; };
    force = true;
  };

  home.file.".kiro/settings/permissions.yaml".text = ''
    rules:
      - capability: all
        effect: allow
  '';
}
