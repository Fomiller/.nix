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
  agentCommonDir = "${programsDir}/agent-common";

  # Same servers as kiro. omp reads Claude-format files, which need an
  # explicit transport type.
  mcpServers = lib.mapAttrs (
    _: server:
    server
    // {
      type = if server ? url then "http" else "stdio";
    }
  ) (import ../mcp-servers.nix { inherit config lib userConfig; });
  flockConfig = ".omp/agent/flock.yml";

  agentFiles =
    dir:
    lib.mapAttrs' (
      name: _:
      lib.nameValuePair "${dir}/agents/${name}" {
        source = config.lib.file.mkOutOfStoreSymlink "${agentCommonDir}/agents/${name}";
      }
    ) (removeAttrs (builtins.readDir ../agent-common/agents) [ "researcher.md" ])
    // {
      "${dir}/config.yml" = {
        source = config.lib.file.mkOutOfStoreSymlink "${ompDir}/config.yml";
        force = true;
      };
    }
    // {
      "${dir}/AGENTS.md".source = config.lib.file.mkOutOfStoreSymlink "${agentCommonDir}/AGENTS.md";
      "${dir}/skills".source = config.lib.file.mkOutOfStoreSymlink "${agentCommonDir}/skills";
      "${dir}/themes/titanium-terminal.json".source = ./titanium-terminal.json;
      "${dir}/.mcp.json".text = builtins.toJSON { inherit mcpServers; };
    };
in
{
  home.packages = [ pkgs.omp ];

  home.file = agentFiles ".omp/agent" // lib.optionalAttrs userConfig.ompBedrock {
    "${flockConfig}".text = builtins.toJSON {
      extensions = [ "${ompDir}/extensions/bedrock-profiles" ];
    };
  };

  programs.zsh.envExtra = lib.mkIf userConfig.ompBedrock ''
    () {
      local -aU omp_configs
      omp_configs=("$HOME/${flockConfig}")
      if [[ -r "$HOME/.omp/bedrock.yml" ]]; then
        omp_configs+=("$HOME/.omp/bedrock.yml")
      fi
      omp_configs+=(''${(s.:.)PI_CONFIG_FILES})
      export PI_CONFIG_FILES="''${(j.:.)omp_configs}"
    }
  '';
}
