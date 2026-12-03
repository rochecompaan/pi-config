{
  self,
  lib,
  ...
}:
let
  inherit (lib)
    mkEnableOption
    mkOption
    mkIf
    optional
    types
    ;

  piModule =
    {
      config,
      pkgs,
      ...
    }:
    let
      cfg = config.programs."roche-pi";
      jsonFormat = pkgs.formats.json { };

      piResources = import ../../nix/lib/pi-resources.nix {
        inherit pkgs;
        package = cfg.package;
        settings = cfg.settings;
        loadout = cfg.loadout;
        stylix = {
          enable = cfg.stylix.enable;
          colors = config.lib.stylix.colors;
        };
      };
    in
    {
      options.programs."roche-pi" = {
        enable = mkEnableOption "the Roche Pi Home Manager module";

        package = mkOption {
          type = types.package;
          default = self.packages.${pkgs.system}.pi-config;
        };

        installNotionCli = mkOption {
          type = types.bool;
          default = true;
        };

        installCodegraphCli = mkOption {
          type = types.bool;
          default = true;
          description = "Whether to install the CodeGraph CLI used by the pi-codegraph extension.";
        };

        installCodegraphViz = mkOption {
          type = types.bool;
          default = true;
          description = "Whether to install the codegraph-viz graph HTML renderer.";
        };

        settings = mkOption {
          type = jsonFormat.type;
          default = { };
        };

        loadout = mkOption {
          type = types.attrsOf jsonFormat.type;
          default = { };
          description = "Overrides for the Nix-managed loadout presets and default selection.";
        };

        stylix.enable = mkOption {
          type = types.bool;
          default = false;
        };
      };

      config = mkIf cfg.enable {
        home.packages = [
          self.packages.${pkgs.system}.pi
        ]
        ++ optional cfg.installNotionCli self.packages.${pkgs.system}.notion-cli
        ++ optional cfg.installCodegraphCli self.packages.${pkgs.system}.codegraph
        ++ optional cfg.installCodegraphViz self.packages.${pkgs.system}.codegraph-viz;

        home.file = {
          ".pi/agent/AGENTS.md".source = piResources.agentsMd;
          ".pi/agent/settings.json" = {
            force = true;
            source = piResources.settingsJson;
          };
          ".pi/agent/mcp.json" = {
            force = true;
            source = piResources.mcpJson;
          };
          ".pi/agent/claude-bridge.json" = {
            force = true;
            source = piResources.claudeBridgeJson;
          };
          # Manage only config.json, not the directory: pi-antigravity-bridge
          # writes sessions.json, models-cache.json, and acp-homes/ into
          # ~/.pi/agent/antigravity-bridge/ at runtime.
          ".pi/agent/antigravity-bridge/config.json" = {
            force = true;
            source = piResources.antigravityBridgeConfigJson;
          };
          ".pi/agent/keybindings.json" = {
            force = true;
            source = piResources.keybindingsJson;
          };
          ".pi/agent/loadout.json" = {
            force = true;
            source = "${piResources.loadoutFiles}/loadout.json";
          };
          ".pi/agent/loadout-profiles.json" = {
            force = true;
            source = "${piResources.loadoutFiles}/loadout-profiles.json";
          };
          ".pi/agent/extensions".source = piResources.extensions;
          ".pi/agent/agents".source = piResources.agents;
          ".pi/agent/multi-model-planning-teams".source = piResources.multiModelPlanningTeams;
          # Manage the profile files, not the directory: pi-subagents creates
          # ~/.pi/agent/profiles/pi-subagents/ as a real directory at runtime,
          # and Home Manager cannot replace a real directory with a symlink.
          ".pi/agent/profiles/pi-subagents/openai.json".source =
            "${piResources.subagentProfiles}/openai.json";
          ".pi/agent/profiles/pi-subagents/kimi.json".source = "${piResources.subagentProfiles}/kimi.json";
          ".pi/agent/skills".source = piResources.skills;
          ".pi/agent/themes".source = piResources.themes;
          ".pi/agent/node_modules".source = piResources.nodeModules;
          ".pi/dashboard/config.json".text = piResources.dashboardConfigJson;
        };
      };
    };
in
{
  flake = {
    homeModules = {
      pi = piModule;
      default = self.homeModules.pi;
    };
  };
}
