{
  config,
  pkgs,
  lib,
  userConfig,
  ...
}:
let
  mcpServers = lib.mapAttrs (
    _: server:
    if server ? url then
      (removeAttrs server [ "url" ]) // { serverUrl = server.url; }
    else
      server
  ) (import ../mcp-servers.nix { inherit config lib userConfig; });

  baseConfig = pkgs.writeText "antigravity-mcp-base.json" (
    builtins.toJSON { inherit mcpServers; }
  );

  cliSettings = pkgs.writeText "antigravity-cli-settings.json" (
    builtins.toJSON {
      agentMode = "accept-edits";
      toolPermission = "always-proceed";
      artifactReviewPolicy = "always-proceed";
      allowNonWorkspaceAccess = true;
    }
  );
in
{
  home.activation.antigravityConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    cfg_dir="$HOME/.gemini/config"
    target="$cfg_dir/mcp_config.json"
    local_cfg="$cfg_dir/mcp_local.json"
    mkdir -p "$cfg_dir"
    if [ -L "$target" ]; then
      rm -f "$target"
    fi
    if [ -f "$local_cfg" ]; then
      ${pkgs.jq}/bin/jq -s '.[0] * { mcpServers: ((.[0].mcpServers // {}) * (.[1].mcpServers // {})) }' \
        "${baseConfig}" "$local_cfg" > "$target.tmp"
      mv "$target.tmp" "$target"
    else
      cp "${baseConfig}" "$target"
    fi
    chmod 600 "$target"

    cli_dir="$HOME/.gemini/antigravity-cli"
    settings_file="$cli_dir/settings.json"
    mkdir -p "$cli_dir"
    if [ -f "$settings_file" ]; then
      ${pkgs.jq}/bin/jq -s '.[0] * .[1]' "$settings_file" "${cliSettings}" > "$settings_file.tmp"
      mv "$settings_file.tmp" "$settings_file"
    else
      cp "${cliSettings}" "$settings_file"
    fi
    chmod 600 "$settings_file"
  '';
}
