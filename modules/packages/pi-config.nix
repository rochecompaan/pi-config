{ inputs, ... }:
{
  perSystem =
    {
      pkgs,
      self',
      system,
      ...
    }:
    let
      upstreamPi = inputs.llm-agents.packages.${system}.pi;
      piPackage = import ../../nix/packages/pi-patched.nix {
        inherit pkgs upstreamPi;
      };
      piIntervals = self'.packages."pi-intervals";

      # Use the current Claude Code CLI from llm-agents instead of the bridge's
      # bundled Agent SDK executable. This keeps Claude model support current
      # without waiting for another bridge dependency release.
      claudeCode = inputs.llm-agents.packages.${system}.claude-code;

      piDeps = import ../../nix/packages/pi-deps.nix { inherit pkgs; };

      piSettings = import ../../nix/lib/pi-settings.nix {
        inherit (pkgs) lib;
      };

      themeLib = import ../../nix/lib/theme.nix { };

      fallbackPalette = {
        base00 = "282828";
        base01 = "3c3836";
        base02 = "504945";
        base03 = "665c54";
        base04 = "bdae93";
        base05 = "d5c4a1";
        base06 = "ebdbb2";
        base07 = "fbf1c7";
        base08 = "fb4934";
        base09 = "fe8019";
        base0A = "fabd2f";
        base0B = "b8bb26";
        base0C = "8ec07c";
        base0D = "83a598";
        base0E = "d3869b";
        base0F = "d65d0e";
      };

      settings = piSettings {
        piVersion = piPackage.version;
        inherit (piDeps) packagePaths;
      };

      stylixTheme = themeLib.mkStylixTheme fallbackPalette;

      settingsJson = pkgs.writeText "settings.json" (builtins.toJSON settings);

      claudeBridgeJson = pkgs.writeText "claude-bridge.json" (
        builtins.toJSON (
          pkgs.lib.recursiveUpdate (builtins.fromJSON (builtins.readFile ../../claude-bridge.json)) {
            provider.pathToClaudeCodeExecutable = "${claudeCode}/bin/claude";
          }
        )
      );
      mcpJson = pkgs.writeText "mcp.json" (
        builtins.toJSON {
          mcpServers = {
            context-mode = {
              command = "${piDeps.contextMode}/bin/context-mode";
            };
          };
        }
      );
      stylixJson = pkgs.writeText "stylix.json" (builtins.toJSON stylixTheme);

      voiceNativeLoadExtension = pkgs.writeText "pi-voice-native-load.ts" ''
        import assert from "node:assert/strict";
        import { Recorder } from "${piDeps.piVoice}/lib/node_modules/@earendil-works/pi-voice/node_modules/@handy-computer/recorder/index.js";
        import { backendAvailable } from "${piDeps.piVoice}/lib/node_modules/@earendil-works/pi-voice/node_modules/transcribe-cpp/dist/index.js";
        // The entry point defers these first-use modules until a voice command.
        import "${piDeps.piVoice}/lib/node_modules/@earendil-works/pi-voice/src/runtime.ts";
        import "${piDeps.piVoice}/lib/node_modules/@earendil-works/pi-voice/src/audio.ts";
        import "${piDeps.piVoice}/lib/node_modules/@earendil-works/pi-voice/src/visualizer.ts";
        import "${piDeps.piVoice}/lib/node_modules/@earendil-works/pi-voice/src/settings-menu.ts";

        export default function () {
          assert.equal(typeof Recorder, "function");
          // This loads the shared transcription library without a model download.
          assert.equal(backendAvailable("cpu"), true);

          console.error("PI_VOICE_NATIVE_LOADED");
        }
      '';

      basePiConfig = pkgs.runCommand "pi-config-base" { } ''
        mkdir -p "$out" "$out/node_modules"

        cp ${../../package.json} "$out/package.json"
        cp ${../../.npmignore} "$out/.npmignore"
        cp ${../../AGENTS.md} "$out/AGENTS.md"
        cp ${settingsJson} "$out/settings.json"
        cp ${mcpJson} "$out/mcp.json"
        cp ${claudeBridgeJson} "$out/claude-bridge.json"
        mkdir -p "$out/antigravity-bridge"
        cp ${../../antigravity-bridge/config.json} "$out/antigravity-bridge/config.json"
        cp ${../../keybindings.json} "$out/keybindings.json"

        cp -r ${../../extensions} "$out/extensions"
        cp -r ${../../skills} "$out/skills"
        cp -r ${../../themes} "$out/themes"
        cp -r ${../../agents} "$out/agents"
        cp -r ${../../multi-model-planning-teams} "$out/multi-model-planning-teams"

        mkdir -p "$out/profiles"
        cp -r ${../../profiles}/pi-subagents "$out/profiles/pi-subagents"

        chmod u+w "$out/extensions" "$out/skills"
        ln -s ${piIntervals} "$out/extensions/pi-intervals"
        ln -s ${piIntervals}/skills/intervals-time-entries "$out/skills/intervals-time-entries"
        ln -s ${piDeps.simpleEnglishSrc}/skills/simple-english "$out/skills/simple-english"

        chmod u+w "$out/themes"
        cp ${stylixJson} "$out/themes/stylix.json"

        ln -s ${piDeps.nodeModulePaths.diff} "$out/node_modules/diff"
      '';

      loadoutCatalog = import ../../nix/packages/pi-loadout-catalog.nix {
        inherit pkgs;
        pi = piPackage;
        configPackage = basePiConfig;
        suiteRoots = {
          superpowers = piDeps.superpowers;
          matt = piDeps.mattPocockSkills;
        };
      };

      loadoutFiles = import ../../nix/lib/loadout-files.nix {
        inherit pkgs;
        catalog = loadoutCatalog;
      };

      piConfig = pkgs.runCommand "pi-config" { } ''
        mkdir -p "$out"
        cp -r ${basePiConfig}/. "$out"
        ln -s ${loadoutCatalog} "$out/loadout-catalog.json"
        ln -s ${loadoutFiles}/loadout.json "$out/loadout.json"
        ln -s ${loadoutFiles}/loadout-profiles.json "$out/loadout-profiles.json"
      '';
    in
    {
      packages = {
        "pi-config" = piConfig;
        default = piConfig;
      };

      checks = {
        "pi-config-build" = piConfig;

        "pi-voice-native-load" = pkgs.runCommand "pi-voice-native-load" { } ''
          export HOME="$TMPDIR/home"
          mkdir -p "$HOME"

          set +e
          ${piPackage}/bin/pi \
            -p "Say ok" \
            --no-tools \
            --provider __invalid__ \
            -e ${voiceNativeLoadExtension} \
            > "$TMPDIR/pi.log" 2>&1
          pi_status=$?
          set -e

          if ! ${pkgs.gnugrep}/bin/grep -q "PI_VOICE_NATIVE_LOADED" "$TMPDIR/pi.log"; then
            cat "$TMPDIR/pi.log"
            exit 1
          fi

          touch "$out"
        '';
      };
    };
}
