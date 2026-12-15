{
  config,
  pkgs,
  lib,
  userConfig,
  ...
}:
let
  # Live-checkout paths, as in programs/claude-code: out-of-store symlinks keep
  # these files editable in place, and writable by omp itself (/settings and
  # `omp config set` save through the config.yml symlink into the repo).
  programsDir = "${config.home.homeDirectory}/dev/personal/.nix/modules/home-manager/programs";
  ompDir = "${programsDir}/omp";
  claudeDir = "${programsDir}/claude-code";

  # Same servers as kiro. omp reads Claude-format files, which need an
  # explicit transport type.
  mcpServers = lib.mapAttrs (
    _: server:
    server
    // {
      type = if server ? url then "http" else "stdio";
    }
  ) (import ../mcp-servers.nix { inherit config lib userConfig; });
  profileDisplayConfig = ".omp/profiles/${userConfig.ompProfile}/agent/display.yml";

  # The profile's own config.yml is left unmanaged: it holds the Bedrock
  # roles and is written by omp.
  agentFiles =
    dir: withConfig:
    lib.mapAttrs' (
      name: _:
      lib.nameValuePair "${dir}/agents/${name}" {
        source = config.lib.file.mkOutOfStoreSymlink "${claudeDir}/agents/${name}";
      }
    ) (removeAttrs (builtins.readDir ../claude-code/agents) [ "researcher.md" ])
    // lib.optionalAttrs withConfig {
      "${dir}/config.yml" = {
        source = config.lib.file.mkOutOfStoreSymlink "${ompDir}/config.yml";
        force = true;
      };
    }
    // {
      "${dir}/AGENTS.md".source = config.lib.file.mkOutOfStoreSymlink "${claudeDir}/CLAUDE.md";
      "${dir}/skills".source = config.lib.file.mkOutOfStoreSymlink "${claudeDir}/skills";
      "${dir}/.mcp.json".text = builtins.toJSON { inherit mcpServers; };
    };
in
{
  home.packages = [ pkgs.omp ];

  home.file =
    agentFiles ".omp/agent" true
    // lib.optionalAttrs (userConfig.ompProfile != null) (
      agentFiles ".omp/profiles/${userConfig.ompProfile}/agent" false
      // {
        "${profileDisplayConfig}".text = ''
          display:
            toolActivity: concise
            showTokenUsage: false
          hideThinkingBlock: true
        '';
      }
    );

  home.sessionVariables = lib.mkIf (userConfig.ompProfile != null) {
    OMP_PROFILE = userConfig.ompProfile;
    PI_CONFIG_FILES = "${config.home.homeDirectory}/${profileDisplayConfig}";
  };
}
