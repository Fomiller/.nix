{
  config,
  pkgs,
  lib,
  ...
}:
let
  # Live-checkout paths, as in programs/claude-code: out-of-store symlinks keep
  # these files editable in place, and writable by omp itself (/settings and
  # `omp config set` save through the config.yml symlink into the repo).
  programsDir = "${config.home.homeDirectory}/dev/personal/.nix/modules/home-manager/programs";
  ompDir = "${programsDir}/omp";
  claudeDir = "${programsDir}/claude-code";
in
{
  home.packages = [ pkgs.omp ];

  # Agents are linked one file at a time, unlike skills below: `omp agents
  # unpack` writes into ~/.omp/agent/agents, and a whole-directory symlink would
  # land those files in the claude-code checkout. researcher.md is left out
  # because every tool it names is a claude.ai Atlassian connector; omp has no
  # such tools, so it would run with an empty toolset.
  home.file =
    lib.mapAttrs' (
      name: _:
      lib.nameValuePair ".omp/agent/agents/${name}" {
        source = config.lib.file.mkOutOfStoreSymlink "${claudeDir}/agents/${name}";
      }
    ) (removeAttrs (builtins.readDir ../claude-code/agents) [ "researcher.md" ])
    // {
      ".omp/agent/config.yml" = {
        source = config.lib.file.mkOutOfStoreSymlink "${ompDir}/config.yml";
        force = true;
      };
      ".omp/agent/AGENTS.md".source = config.lib.file.mkOutOfStoreSymlink "${claudeDir}/CLAUDE.md";
      # omp writes learned skills to managed-skills/, never skills/, so one
      # directory symlink is safe and new skills load without a switch.
      ".omp/agent/skills".source = config.lib.file.mkOutOfStoreSymlink "${claudeDir}/skills";
      # Same servers as Claude Code. Generated into .mcp.json, which omp reads
      # but never writes, so `/mcp add` and `/mcp disable` still have a writable
      # ~/.omp/agent/mcp.json. omp expands ${ARGOCD_API_TOKEN} from the
      # environment at discovery time.
      ".omp/agent/.mcp.json".text = builtins.toJSON {
        inherit (config.programs.claude-code) mcpServers;
      };
    };
}
