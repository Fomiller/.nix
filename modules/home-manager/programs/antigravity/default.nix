{
  config,
  pkgs,
  lib,
  userConfig,
  ...
}:
let
  agentCommonDir = "${config.home.homeDirectory}/dev/personal/.nix/modules/home-manager/programs/agent-common";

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
      altScreenMode = "always";
      notifications = true;
      usageIndicators = [
        "context"
        "quota"
        "reset"
      ];
      statusLine = {
        type = "command";
        command = "claude-statusline";
      };
    }
  );

  stripFrontmatter =
    raw:
    let
      parts = lib.splitString "\n---\n" raw;
    in
    {
      frontmatter = builtins.head parts;
      body = lib.concatStringsSep "\n---\n" (lib.tail parts);
    };

  eli5Rule =
    let
      parsed = stripFrontmatter (builtins.readFile ../agent-common/output-styles/ELI5.md);
    in
    ''
      ---
      trigger: always_on
      description: ELI5 output style — ASD-STE100 Simplified Technical English, short sentences, plain words.
      ---
      ${parsed.body}'';

  rtkHook = pkgs.writeShellScript "agy-rtk-hook" ''
    set -euo pipefail
    cmd=$(${pkgs.jq}/bin/jq -r '.toolCall.args.CommandLine // empty')
    if [ -z "$cmd" ]; then
      printf '{"decision":"allow"}\n'
      exit 0
    fi

    rc=0
    rewritten=$(${pkgs.rtk}/bin/rtk rewrite "$cmd" 2>/dev/null) || rc=$?
    if { [ "$rc" -eq 0 ] || [ "$rc" -eq 3 ]; } && [ -n "$rewritten" ] && [ "$rewritten" != "$cmd" ]; then
      ${pkgs.jq}/bin/jq -cn --arg cmd "$rewritten" '{decision: "allow", overwrite: {CommandLine: $cmd}}'
    else
      printf '{"decision":"allow"}\n'
    fi
  '';

  hooksConfig = builtins.toJSON {
    rtk = {
      PreToolUse = [
        {
          matcher = "run_command";
          hooks = [
            {
              type = "command";
              command = "${rtkHook}";
              timeout = 10;
            }
          ];
        }
      ];
    };
  };

  # Antigravity hangs if a subagent's `tools` list names Claude Code tools
  # (Read, Bash, etc.), so reuse each agent's prompt body from agent-common but
  # swap the frontmatter for Antigravity-native tool names and model tiers.
  mkAgent =
    name:
    { tools, model }:
    let
      parsed = stripFrontmatter (builtins.readFile (../agent-common/agents + "/${name}.md"));
      descriptionLine = lib.findFirst (lib.hasPrefix "description:") "description: ${name}" (
        lib.splitString "\n" parsed.frontmatter
      );
      toolsYaml = lib.concatMapStringsSep "\n" (t: "  - ${t}") tools;
    in
    ''
      ---
      name: ${name}
      ${descriptionLine}
      tools:
      ${toolsYaml}
      subagent: true
      mainAgent: false
      model: ${model}
      ---
      ${parsed.body}'';

  agents = {
    architect = {
      model = "pro";
      tools = [
        "read_file"
        "run_command"
        "search_web"
        "send_message"
      ];
    };
    create-pr = {
      model = "inherit";
      tools = [
        "read_file"
        "run_command"
        "manage_task"
        "call_mcp_tool"
        "send_message"
      ];
    };
    implementer = {
      model = "inherit";
      tools = [
        "read_file"
        "edit_file"
        "write_file"
        "run_command"
        "manage_task"
        "send_message"
      ];
    };
    researcher = {
      model = "inherit";
      tools = [
        "read_file"
        "search_web"
        "call_mcp_tool"
        "list_resources"
        "read_resource"
        "send_message"
      ];
    };
  };
in
{
  home.file =
    lib.mapAttrs' (
      name: _:
      lib.nameValuePair ".gemini/config/skills/${name}" {
        source = config.lib.file.mkOutOfStoreSymlink "${agentCommonDir}/skills/${name}";
      }
    ) (builtins.readDir ../agent-common/skills)
    // lib.mapAttrs' (
      name: spec:
      lib.nameValuePair ".gemini/config/agents/${name}.md" {
        text = mkAgent name spec;
      }
    ) agents
    // {
      ".gemini/config/AGENTS.md".source =
        config.lib.file.mkOutOfStoreSymlink "${agentCommonDir}/AGENTS.md";
      ".gemini/config/rules/eli5.md".text = eli5Rule;
      ".gemini/config/hooks.json".text = hooksConfig;
    };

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
