{ pkgs }:
if pkgs.stdenv.hostPlatform.system != "x86_64-linux" then
  throw "pi-deps only supports x86_64-linux because bundled native artifacts are linux-x64"
else
  let
    pins = builtins.fromJSON (builtins.readFile ../dependency-pins.json);

    # dependency-source: pi-voice
    piVoiceSrc = pkgs.fetchFromGitHub {
      owner = "earendil-works";
      repo = "pi-voice";
      inherit (pins."pi-voice") rev hash;
    };

    piVoice = import ./pi-voice.nix {
      inherit pkgs;
      src = piVoiceSrc;
      pin = pins."pi-voice";
    };

    # dependency-source: pi-loadout
    piLoadoutSrc = pkgs.fetchzip {
      name = "pi-loadout-${pins."pi-loadout".version}";
      inherit (pins."pi-loadout") url hash;
    };

    piLoadout = pkgs.applyPatches {
      name = "pi-loadout-${pins."pi-loadout".version}";
      src = piLoadoutSrc;
      patches = [
        ../../patches/pi-loadout-startup-selection.patch
        ../../patches/pi-loadout-managed-files.patch
        ../../patches/pi-loadout-agent-dir.patch
      ];
    };

    # dependency-source: pi-vim
    piVim = pkgs.fetchzip {
      name = "pi-vim-${pins."pi-vim".version}";
      inherit (pins."pi-vim") url hash;
    };

    piAntigravityBridgePackageLock = ./pi-antigravity-bridge-package-lock.json;

    # Gemini provider that drives the user's own `agy` CLI (ACP engine).
    # dependency-source: pi-antigravity-bridge
    piAntigravityBridgeSrc = pkgs.fetchzip {
      inherit (pins."pi-antigravity-bridge") url hash;
    };

    piAntigravityBridge = pkgs.buildNpmPackage {
      pname = "pi-antigravity-bridge";
      inherit (pins."pi-antigravity-bridge") version;
      src = piAntigravityBridgeSrc;

      inherit (pins."pi-antigravity-bridge") npmDepsHash;

      dontNpmBuild = true;
      makeCacheWritable = true;
      npmInstallFlags = [
        "--omit=dev"
        "--omit=peer"
      ];

      postPatch = ''
        cp ${piAntigravityBridgePackageLock} package-lock.json
      '';
    };

    # Preserve the upstream lock's versions and restore missing registry hashes.
    # The updater regenerates this lock from each selected source revision.
    piClaudeBridgePackageLock = ./pi-claude-bridge-package-lock.json;

    # Follow upstream main until a release includes upstream #262, which
    # fixes forked pi-subagents children (upstream #249). Then return the
    # updater catalog entry to git-stable-tag.
    # dependency-source: pi-claude-bridge
    piClaudeBridgeSrc = pkgs.fetchFromGitHub {
      owner = "elidickinson";
      repo = "pi-claude-bridge";
      inherit (pins."pi-claude-bridge") rev hash;
    };

    piClaudeBridge = pkgs.buildNpmPackage {
      pname = "pi-claude-bridge";
      inherit (pins."pi-claude-bridge") version;
      src = piClaudeBridgeSrc;

      nativeBuildInputs = [ pkgs.autoPatchelfHook ];
      buildInputs = [ pkgs.stdenv.cc.cc.lib ];

      inherit (pins."pi-claude-bridge") npmDepsHash;

      dontNpmBuild = true;
      makeCacheWritable = true;
      npmInstallFlags = [
        "--omit=dev"
        "--omit=peer"
      ];

      postPatch = ''
        cp ${piClaudeBridgePackageLock} package-lock.json
      '';

      doInstallCheck = true;
      installCheckPhase = ''
        claude="$out/lib/node_modules/pi-claude-bridge/node_modules/@anthropic-ai/claude-agent-sdk-linux-x64/claude"
        claudeVersion="$("$claude" --version)" || exit $?
        if [[ ! "$claudeVersion" =~ ^[0-9]+\.[0-9]+\.[0-9]+[[:space:]]\(Claude[[:space:]]Code\)$ ]]; then
          echo "Unexpected Claude Code version output: $claudeVersion" >&2
          exit 1
        fi
      '';
    };

    # dependency-source: pi-subagents
    piSubagentsSrc = pkgs.fetchgit {
      url = "https://github.com/nicobailon/pi-subagents.git";
      inherit (pins."pi-subagents") rev sha256;
    };

    piSubagents = pkgs.buildNpmPackage {
      pname = "pi-subagents";
      inherit (pins."pi-subagents") version;
      src = piSubagentsSrc;

      inherit (pins."pi-subagents") npmDepsHash;

      dontNpmBuild = true;
      npmInstallFlags = [
        "--omit=dev"
        "--omit=peer"
      ];
    };

    # dependency-source: pi-schedule-prompt
    piSchedulePromptSrc = pkgs.fetchgit {
      url = "https://github.com/tintinweb/pi-schedule-prompt.git";
      inherit (pins."pi-schedule-prompt") rev sha256;
    };

    # Pi loads ./src/index.ts directly, so no build step is needed.
    piSchedulePrompt = pkgs.buildNpmPackage {
      pname = "pi-schedule-prompt";
      inherit (pins."pi-schedule-prompt") version;
      src = piSchedulePromptSrc;

      inherit (pins."pi-schedule-prompt") npmDepsHash;

      dontNpmBuild = true;
      npmInstallFlags = [
        "--omit=dev"
        "--omit=peer"
      ];
    };

    # dependency-source: remote-pi-extension
    remotePiExtensionSrc = pkgs.fetchzip {
      inherit (pins."remote-pi-extension") url hash;
    };

    remotePiExtension = pkgs.buildNpmPackage {
      pname = "remote-pi";
      inherit (pins."remote-pi-extension") version;
      src = remotePiExtensionSrc;

      # Keep its shared CLI entry usable without Pi's extension-only modules.
      # Let a sandbox launcher keep the mesh in Pi's agent directory when Pi
      # cannot write to HOME.
      patches = [
        ../../patches/remote-pi-host-imports.patch
        ../../patches/remote-pi-agent-dir.patch
      ];

      inherit (pins."remote-pi-extension") npmDepsHash;

      dontNpmBuild = true;
      makeCacheWritable = true;
      npmInstallFlags = [ "--omit=dev" ];

      postPatch = ''
        cp ${./remote-pi-package-lock.json} package-lock.json
      '';

      postInstall = ''
        rm -rf "$out/bin"

        # Temporary until remote-pi declares host modules as peers upstream.
        # Patch after npm installation to keep the upstream lockfile unchanged.
        ${pkgs.nodejs}/bin/node <<'NODE'
        const fs = require("node:fs");
        const path = require("node:path");
        const packageRoot = path.join(process.env.out, "lib/node_modules/remote-pi");
        const manifestPath = path.join(packageRoot, "package.json");
        const manifest = JSON.parse(fs.readFileSync(manifestPath, "utf8"));
        const hostPackages = [
          "@earendil-works/pi-ai",
          "@earendil-works/pi-agent-core",
          "@earendil-works/pi-coding-agent",
          "@earendil-works/pi-tui",
          "typebox",
        ];
        for (const name of hostPackages) {
          if (Object.hasOwn(manifest.dependencies, name)) {
            delete manifest.dependencies[name];
            manifest.peerDependencies ??= {};
            manifest.peerDependencies[name] = "*";
          }
          fs.rmSync(path.join(packageRoot, "node_modules", name), {
            recursive: true,
            force: true,
          });
        }
        fs.rmSync(path.join(packageRoot, "node_modules/.bin/pi"), { force: true });
        fs.writeFileSync(manifestPath, JSON.stringify(manifest, null, 2) + "\n");
        NODE
      '';
    };

    # dependency-source: patchmill
    patchmillSrc = pkgs.fetchgit {
      url = "https://github.com/rochecompaan/patchmill.git";
      inherit (pins.patchmill) rev sha256;
    };

    # dependency-source: simple-english
    simpleEnglishSrc = pkgs.fetchgit {
      url = "https://github.com/AminBlg/SimpleEnglish.git";
      inherit (pins."simple-english") rev sha256;
    };

    # dependency-source: superpowers
    superpowersSrc = pkgs.fetchgit {
      url = "https://github.com/obra/superpowers.git";
      inherit (pins.superpowers) rev sha256;
    };

    superpowers = pkgs.applyPatches {
      name = "superpowers";
      src = superpowersSrc;
      patches = [ ../../patches/superpowers-loadout-bootstrap.patch ];
    };

    # dependency-source: mattpocock-skills
    mattPocockSkillsSrc = pkgs.fetchgit {
      url = "https://github.com/mattpocock/skills.git";
      inherit (pins."mattpocock-skills") rev sha256;
    };

    mattPocockSkills = pkgs.runCommand "mattpocock-skills" { } ''
      mkdir -p "$out/skills"
      cp -r ${mattPocockSkillsSrc}/skills/engineering "$out/skills/engineering"
      cp -r ${mattPocockSkillsSrc}/skills/productivity "$out/skills/productivity"
    '';

    # dependency-source: diff
    diffPackageSrc = pkgs.fetchurl {
      inherit (pins.diff) url sha256;
    };

    diffPackage = pkgs.runCommand "diff-npm" { } ''
      mkdir -p $out/lib/node_modules/diff
      cd $out/lib/node_modules/diff
      ${pkgs.gnutar}/bin/tar -xzf ${diffPackageSrc} --strip-components=1
    '';

    # dependency-source: context-mode
    contextModeSrc = pkgs.fetchurl {
      inherit (pins."context-mode") url hash;
    };

    # dependency-source: pi-auto-reload
    piAutoReload = pkgs.fetchzip {
      name = "pi-auto-reload-${pins."pi-auto-reload".version}";
      inherit (pins."pi-auto-reload") url hash;
    };

    # dependency-source: pi-codegraph
    piCodegraph = pkgs.fetchzip {
      name = "pi-codegraph-${pins."pi-codegraph".version}";
      inherit (pins."pi-codegraph") url hash;
    };

    # dependency-source: pi-context-paging
    piContextPaging = pkgs.fetchFromGitHub {
      name = "pi-context-paging-${pins."pi-context-paging".version}";
      owner = "rochecompaan";
      repo = "pi-context-paging";
      inherit (pins."pi-context-paging") rev hash;
    };

    # dependency-source: codegraph
    codegraphShimSrc = pkgs.fetchzip {
      name = "codegraph-shim-${pins.codegraph.version}";
      inherit (pins.codegraph) url hash;
    };

    # dependency-source: codegraph-linux-x64
    codegraphLinuxX64Src = pkgs.fetchzip {
      name = "codegraph-linux-x64-${pins."codegraph-linux-x64".version}";
      inherit (pins."codegraph-linux-x64") url hash;
    };

    # The npm thin installer (npm-shim.js) resolves the platform bundle as a
    # sibling package under the same @colbymchenry scope via require.resolve,
    # then execs the bundle's launcher, which runs the vendored Node 24 binary.
    # CODEGRAPH_NO_DOWNLOAD keeps the shim's network self-heal fallback off so
    # the CLI stays fully store-resolved.
    codegraphCli =
      pkgs.runCommand "codegraph-${pins.codegraph.version}"
        {
          nativeBuildInputs = [ pkgs.autoPatchelfHook ];
          buildInputs = [ pkgs.stdenv.cc.cc.lib ];
        }
        ''
          mkdir -p $out/lib/node_modules/@colbymchenry/codegraph
          cp -r ${codegraphShimSrc}/. $out/lib/node_modules/@colbymchenry/codegraph/
          cp -r ${codegraphLinuxX64Src} $out/lib/node_modules/@colbymchenry/codegraph-linux-x64
          chmod -R u+w $out/lib/node_modules/@colbymchenry/codegraph-linux-x64
          chmod +x $out/lib/node_modules/@colbymchenry/codegraph-linux-x64/bin/codegraph
          chmod +x $out/lib/node_modules/@colbymchenry/codegraph-linux-x64/node
          autoPatchelf $out/lib/node_modules/@colbymchenry/codegraph-linux-x64

          mkdir -p $out/bin
          cat > $out/bin/codegraph <<EOF
          #!${pkgs.runtimeShell}
          export CODEGRAPH_NO_DOWNLOAD=1
          exec ${pkgs.nodejs}/bin/node $out/lib/node_modules/@colbymchenry/codegraph/npm-shim.js "\$@"
          EOF
          chmod +x $out/bin/codegraph
        '';

    # context-mode 2.x ships as prebuilt bundles with no npm dependencies and
    # needs Node >= 24.15 for node:sqlite.
    contextMode =
      pkgs.runCommand "context-mode-${pins."context-mode".version}"
        { nativeBuildInputs = [ pkgs.gnutar ]; }
        ''
          pkg=$out/lib/node_modules/context-mode
          mkdir -p $pkg
          tar -xzf ${contextModeSrc} -C $pkg --strip-components=1
          chmod -R u+w $pkg

          # Keep Pi's context-mode data with the rest of Pi's state when a
          # launcher, such as a sandbox, selects another agent directory.
          # An explicit CONTEXT_MODE_DATA_DIR wins.
          substituteInPlace $pkg/pi/index.js \
            --replace-fail \
              'function piExtension(pi) {' \
              'function piExtension(pi) {
            const agentDir = process.env.PI_CODING_AGENT_DIR?.trim();
            if (agentDir && !process.env.CONTEXT_MODE_DATA_DIR?.trim()) {
              process.env.CONTEXT_MODE_DATA_DIR = agentDir + "/context-mode";
            }'

          # Under Pi's Bun executable, background jobs look for node on PATH.
          # Pin them to a Node runtime that provides node:sqlite.
          substituteInPlace $pkg/pi/index.js \
            --replace-fail \
              'execPath: process.execPath }, find2 = findRuntime) {' \
              'execPath: process.execPath }, find2 = () => "${pkgs.nodejs}/bin/node") {'

          mkdir -p $out/bin
          cat > $out/bin/context-mode <<EOF
          #!${pkgs.runtimeShell}
          exec ${pkgs.nodejs}/bin/node $pkg/cli.mjs "\$@"
          EOF

          # Claude Code MCP server. Keep its data in Claude's config directory
          # instead of the shared ~/.context-mode default. ctx_execute looks up
          # node on PATH, so make sure one is there.
          cat > $out/bin/context-mode-claude-mcp <<EOF
          #!${pkgs.runtimeShell}
          export PATH="\''${PATH:+\$PATH:}${pkgs.nodejs}/bin"
          if [ -z "\''${CONTEXT_MODE_DATA_DIR:-}" ]; then
            export CONTEXT_MODE_DATA_DIR="\''${CLAUDE_CONFIG_DIR:-\$HOME/.claude}/context-mode"
          fi
          exec ${pkgs.nodejs}/bin/node $pkg/server.mjs --agent claude-code "\$@"
          EOF
          chmod +x $out/bin/context-mode $out/bin/context-mode-claude-mcp
        '';
  in
  {
    inherit
      codegraphCli
      contextMode
      diffPackage
      mattPocockSkills
      mattPocockSkillsSrc
      piAutoReload
      piCodegraph
      piAntigravityBridge
      piClaudeBridge
      piContextPaging
      piVoice
      piLoadout
      piSchedulePrompt
      piSubagents
      patchmillSrc
      piVim
      remotePiExtension
      simpleEnglishSrc
      superpowers
      superpowersSrc
      ;

    # Packages load in this order, after auto-discovered extensions. Keep
    # context paging first so its context handler runs before other packages'.
    packagePaths = [
      "${piContextPaging}"
      "${piAutoReload}"
      "${contextMode}/lib/node_modules/context-mode"
      "${piClaudeBridge}/lib/node_modules/pi-claude-bridge"
      "${piAntigravityBridge}/lib/node_modules/@estebanforge/pi-antigravity-bridge"
      "${piCodegraph}"
      "${piVoice}/lib/node_modules/@earendil-works/pi-voice"
      "${piLoadout}"
      "${mattPocockSkills}"
      "${superpowers}"
      "${piSubagents}/lib/node_modules/pi-subagents"
      "${piSchedulePrompt}/lib/node_modules/pi-schedule-prompt"
      "${piVim}"
      "${remotePiExtension}/lib/node_modules/remote-pi"
    ];

    nodeModulePaths = {
      diff = "${diffPackage}/lib/node_modules/diff";
    };
  }
