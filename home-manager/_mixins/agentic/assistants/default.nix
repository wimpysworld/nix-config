{
  config,
  lib,
  noughtyLib,
  pkgs,
  ...
}:
let
  readFileTrim = path: lib.trim (builtins.readFile path);
  codexDir =
    if config.home.preferXdgDirectories then
      "${config.xdg.configHome}/codex"
    else
      "${config.home.homeDirectory}/.codex";
  geminiDir = "${config.home.homeDirectory}/.gemini";
  antigravityConfigDir = "${geminiDir}/config";
  antigravityEnabled = config.agentic.antigravity.enable or false;
  # Import compose module
  compose = import ./compose.nix {
    inherit lib pkgs;
    gwsEnabled = noughtyLib.userHasTag "developer" && noughtyLib.hostHasTag "cg";
  };
  codingAgentDirs = lib.removeAttrs compose.agentDirs [ "traya" ];

  globalInstructions = readFileTrim ./instructions/global.md;
  piEnabled = noughtyLib.userHasTag "developer";
  diagramPalette = builtins.fromJSON (builtins.readFile ../../../../lib/catppuccin-palette.json);
  diagramColours =
    lib.concatMap
      (
        flavour:
        lib.mapAttrsToList (name: colour: {
          token = "@${flavour}.${name}@";
          value = colour.hex;
        }) diagramPalette.${flavour}.colors
      )
      [
        "latte"
        "mocha"
      ];
  diagramProfile = lib.replaceStrings (map (colour: colour.token) diagramColours) (map (
    colour: colour.value
  ) diagramColours) (builtins.readFile ./diagram-profiles/catppuccin-blue.md);

  # ============ SECRET COMMANDS ============

  # The fixed sops file holding every encrypted assistant prompt body. Each
  # secret command's `command.sops` marker names a top-level key in this file.
  assistantPromptsSopsFile = ../../../../secrets/assistant-prompts.yaml;

  # Collect every secret command with the
  # metadata each platform needs. A command is secret when its directory holds
  # a `command.sops` marker; compose.commandSecretInfo reads the marker and
  # rejects directories that also carry a plaintext command.md. The decrypted
  # body never enters the store: Claude, OpenCode, and Pi receive a sops
  # placeholder substituted at activation; Codex reads the decrypted secret
  # path from its activation script.
  secretCommandList = lib.mapAttrsToList (cmdName: entry: {
    inherit cmdName;
    cmdPath = entry.path;
    info = compose.commandSecretInfo cmdName;
  }) (lib.filterAttrs (_: entry: entry.secret) compose.commandRegistry);

  # sops secret declarations: one per distinct key referenced by a marker.
  secretCommandSecrets = lib.listToAttrs (
    map (
      entry: lib.nameValuePair entry.info.key { sopsFile = assistantPromptsSopsFile; }
    ) secretCommandList
  );

  # Per-platform destination paths for a secret command's rendered file.
  secretClaudePath = cmdName: "${config.home.homeDirectory}/.claude/commands/${cmdName}.md";
  secretOpencodePath = cmdName: "${config.xdg.configHome}/opencode/commands/${cmdName}.md";
  secretPiPath = cmdName: "${config.home.homeDirectory}/.pi/agent/prompts/${cmdName}.md";
  secretAntigravityPath = cmdName: "${antigravityConfigDir}/skills/${cmdName}/SKILL.md";

  # sops templates for Claude, OpenCode, Pi, and Antigravity render in private
  # sops paths. The ownership helper links them for Claude, OpenCode, and Pi,
  # and writes regular files for Antigravity so Go os.ReadDir scans discover them.
  secretCommandTemplates = lib.listToAttrs (
    lib.concatMap (
      entry:
      let
        inherit (entry) cmdName;
        sopsPlaceholder = config.sops.placeholder.${entry.info.key};
        claudeBody = compose.composeCommandFromPrompt "claude" cmdName sopsPlaceholder;
        opencodeBody = compose.composeCommandFromPrompt "opencode" cmdName sopsPlaceholder;
        piBody = compose.composeCommandFromPrompt "pi" cmdName sopsPlaceholder;
        antigravityBody = compose.composeAntigravityCommandSkillFromPrompt cmdName sopsPlaceholder;
      in
      lib.optionals config.programs.claude-code.enable [
        (lib.nameValuePair "assistant-claude-command-${cmdName}" {
          content = claudeBody;
          path = secretClaudePath cmdName;
        })
      ]
      ++ lib.optionals config.programs.opencode.enable [
        (lib.nameValuePair "assistant-opencode-command-${cmdName}" {
          content = opencodeBody;
          path = secretOpencodePath cmdName;
        })
      ]
      ++ lib.optionals piEnabled [
        (lib.nameValuePair "assistant-pi-command-${cmdName}" {
          content = piBody;
          path = secretPiPath cmdName;
        })
      ]
      ++ lib.optionals antigravityEnabled [
        (lib.nameValuePair "assistant-antigravity-command-${cmdName}" {
          content = antigravityBody;
          path = secretAntigravityPath cmdName;
        })
      ]
    ) secretCommandList
  );

  # ============ SECRET SKILLS ============

  # Collect every secret skill with the metadata each platform needs. A skill
  # is secret when its directory holds a `SKILL.sops` marker instead of a
  # plaintext `SKILL.md`; supporting `.sops` markers render beside it so
  # progressive disclosure survives encryption. Decrypted bodies stay outside
  # the store. The ownership helper links rendered templates for Claude,
  # OpenCode, and Pi, and copies decrypted files for Codex.
  secretSkillList = lib.mapAttrsToList (skillName: _: {
    name = skillName;
    inherit ((compose.skillSecretInfo skillName)) key;
    supportFiles = compose.secretSkillSupportFiles skillName;
  }) compose.secretSkillDirs;

  # sops secret declarations: one per key referenced by a secret skill's
  # SKILL.sops marker or by any of its supporting markers.
  secretSkillSecrets = lib.listToAttrs (
    lib.concatMap (
      entry:
      [ (lib.nameValuePair entry.key { sopsFile = assistantPromptsSopsFile; }) ]
      ++ map (
        file: lib.nameValuePair file.key { sopsFile = assistantPromptsSopsFile; }
      ) entry.supportFiles
    ) secretSkillList
  );

  # Per-platform destination directory for a secret skill's rendered files.
  secretSkillClaudeDir = name: "${config.home.homeDirectory}/.claude/skills/${name}";
  secretSkillOpencodeDir = name: "${config.xdg.configHome}/opencode/skills/${name}";
  secretSkillPiDir = name: "${config.home.homeDirectory}/.pi/agent/skills/${name}";
  secretSkillMoltisDir = name: "${config.home.homeDirectory}/.moltis/skills/${name}";
  secretSkillAntigravityDir = name: "${antigravityConfigDir}/skills/${name}";

  # sops template names double as filenames in the rendered-templates
  # directory, so a supporting file's relative path is flattened into a slug.
  secretSkillFileSlug =
    path:
    lib.replaceStrings
      [
        "/"
        "."
      ]
      [
        "-"
        "-"
      ]
      path;

  # sops templates for one platform. Unlike a secret command there is no public
  # frontmatter or prelude to compose around the body: the encrypted value is
  # the entire file, so each template's content is the placeholder alone.
  mkSecretSkillTemplates =
    platform: skillDir:
    lib.concatMap (
      entry:
      let
        dir = skillDir entry.name;
      in
      [
        (lib.nameValuePair "assistant-${platform}-skill-${entry.name}" {
          content = config.sops.placeholder.${entry.key};
          path = "${dir}/SKILL.md";
        })
      ]
      ++ map (
        file:
        lib.nameValuePair "assistant-${platform}-skill-${entry.name}-${secretSkillFileSlug file.path}" {
          content = config.sops.placeholder.${file.key};
          path = "${dir}/${file.path}";
        }
      ) entry.supportFiles
    ) secretSkillList;

  # Secret destinations follow the same client gates as public files.
  secretSkillTemplates = lib.listToAttrs (
    lib.optionals config.programs.claude-code.enable (
      mkSecretSkillTemplates "claude" secretSkillClaudeDir
    )
    ++ lib.optionals config.programs.opencode.enable (
      mkSecretSkillTemplates "opencode" secretSkillOpencodeDir
    )
    ++ lib.optionals piEnabled (mkSecretSkillTemplates "pi" secretSkillPiDir)
    ++ lib.optionals moltisEnabled (mkSecretSkillTemplates "moltis" secretSkillMoltisDir)
    ++ lib.optionals antigravityEnabled (mkSecretSkillTemplates "antigravity" secretSkillAntigravityDir)
  );

  # ============ CLAUDE CODE ============

  claudeAgents = lib.mapAttrs (name: _: compose.composeAgent "claude" name) codingAgentDirs;
  claudeCommands = compose.composeCommands "claude";
  claudeInstructions = compose.composeInstructions "claude";

  # Claude Code output style carrying the house style. The source file is a
  # complete output style, frontmatter included, so it deploys verbatim with
  # a trailing newline restored after compose.nix trims it.
  claudeHouseStyle = compose.houseStyleOutputStyle + "\n";

  # ============ OPENCODE ============

  # Whether a composed instruction text ends with the house-style body, which is
  # how OpenCode and Pi carry the Communication Rules into their system prompt.
  carriesHouseStyle = text: lib.hasSuffix (compose.houseStyleBody + "\n") text;

  opencodeAgents = lib.mapAttrs (name: _: compose.composeAgent "opencode" name) codingAgentDirs;
  opencodeCommands = compose.composeCommands "opencode";
  # OpenCode has no output-style mechanism, so the house style is appended to
  # the global context instead. The composed instructions already end with a
  # newline, so a single extra newline leaves one blank line between them.
  # OpenCode has no tool that runs a command, so each command also deploys as a
  # hidden skill that the model loads by ID.
  opencodeCommandInstructions = ''
    ## Commands on request

    When the user asks you to run a command, load it with the `skill` tool and follow it as if the user typed `/<name>`. The skill ID is the command name, which uses hyphens: "make commit" is `make-commit`. Use the rest of the request as `$ARGUMENTS`.
  '';
  opencodeInstructions =
    compose.composeInstructions "opencode"
    + "\n"
    + opencodeCommandInstructions
    + "\n"
    + compose.houseStyleBody
    + "\n";

  # ============ PI AGENT ============

  # Pi uses its native Agent tool name. The composer adds the worker contract
  # and shared rules without changing other clients or specialist bodies.
  piAgentFiles = lib.mapAttrs' (
    name: _:
    let
      agentPath = ./agents + "/${name}";
      prompt = compose.readBody (agentPath + "/prompt.md");
    in
    {
      name = ".pi/agent/agents/${name}.md";
      value.text = compose.composeAgentFromPrompt "pi" name prompt;
    }
  ) codingAgentDirs;
  piSkillFiles = lib.mapAttrs' (name: skill: {
    name = ".pi/agent/skills/${name}";
    value.source = skill.path;
  }) piSkills;
  piPromptFiles = lib.mapAttrs' (cmdName: _: {
    name = ".pi/agent/prompts/${cmdName}.md";
    value.text = compose.composeCommand "pi" cmdName;
  }) (lib.filterAttrs (_: entry: !entry.secret) compose.commandRegistry);
  # Pi has no tool that runs a prompt template, so name the files.
  piCommandInstructions = ''
    ## Commands on request

    When the user asks you to run a command, read `${config.home.homeDirectory}/.pi/agent/prompts/<name>.md` and follow its body as the coordinator, as if the user typed `/<name>`. Command names use hyphens: "make commit" is `make-commit`. Use the rest of the request as `$ARGUMENTS`. When no file matches, list that directory and use the nearest name, or ask.
  '';
  piCommandSources = compose.commandSources;
  piCommandCollisionCheck = compose.assertNoCommandCollisions {
    context = "Pi prompts (~/.pi/agent/prompts/)";
    sources = piCommandSources;
  };
  # Force the collision check before assembling the Pi home files. The
  # `seq` forces evaluation of `piCommandCollisionCheck`, which either
  # returns `true` or throws with the colliding command name and source
  # paths.
  piHomeFiles = builtins.seq piCommandCollisionCheck (
    {
      # Pi has no output-style mechanism, so the house style is appended to
      # the global instructions. `globalInstructions` is trimmed, so two
      # newlines leave one blank line between them.
      ".pi/agent/AGENTS.md".text =
        globalInstructions + "\n\n" + piCommandInstructions + "\n" + compose.houseStyleBody + "\n";
    }
    // piAgentFiles
    // piSkillFiles
    // piPromptFiles
  );
  opencodeProviderRouterMap = lib.filterAttrs (_: models: models != { }) (
    lib.mapAttrs (name: _: compose.extractOpenCodeProviderModels name) codingAgentDirs
  );
  opencodeProviderRouterVariantMap = lib.filterAttrs (_: variants: variants != { }) (
    lib.mapAttrs (name: _: compose.extractOpenCodeProviderVariants name) codingAgentDirs
  );
  piProviderRouterMap = lib.filterAttrs (_: models: models != { }) (
    lib.mapAttrs (name: _: compose.extractAgentProviderModels name) codingAgentDirs
  );
  piProviderRouterThinkingMap = lib.filterAttrs (_: levels: levels != { }) (
    lib.mapAttrs (name: _: compose.extractAgentProviderThinking name) codingAgentDirs
  );

  # ============ MOLTIS ============

  # Same host gate that `moltis/default.nix` and `mcp/default.nix` use.
  moltisEnabled =
    noughtyLib.isUser [ "martin" ]
    && (config.noughty.host.is.linux || config.noughty.host.is.darwin)
    && noughtyLib.hostHasTag "moltis";
  moltisSopsFile = ../../../../secrets/moltis.yaml;
  moltisAgentName = config.noughty.host.name;
  moltisSoulKey = "SOUL_${lib.toUpper moltisAgentName}";
  moltisSoulSecrets = lib.optionalAttrs moltisEnabled {
    ${moltisSoulKey} = {
      sopsFile = moltisSopsFile;
    };
    SOUL_ALL = {
      sopsFile = moltisSopsFile;
    };
    USER = {
      sopsFile = moltisSopsFile;
    };
  };
  moltisSoulTemplates = lib.optionalAttrs moltisEnabled {
    assistant-moltis-soul = {
      content = "${config.sops.placeholder.${moltisSoulKey}}\n\n${config.sops.placeholder.SOUL_ALL}\n";
    };
    assistant-moltis-user = {
      content = "${config.sops.placeholder.USER}\n";
    };
  };
  moltisSoulOwnedFiles = lib.optionals moltisEnabled (
    map
      (path: {
        inherit path;
        source = config.sops.templates."assistant-moltis-soul".path;
        kind = "file";
        mode = "0600";
      })
      [
        "${config.home.homeDirectory}/.moltis/SOUL.md"
        "${config.home.homeDirectory}/.moltis/agents/main/SOUL.md"
      ]
    ++
      map
        (path: {
          inherit path;
          source = config.sops.templates."assistant-moltis-user".path;
          kind = "file";
          mode = "0600";
        })
        [
          "${config.home.homeDirectory}/.moltis/USER.md"
          "${config.home.homeDirectory}/.moltis/agents/main/USER.md"
        ]
  );

  # Moltis loads ~/.moltis/AGENTS.md as workspace agent instructions and seeds
  # ~/.moltis/agents/main/AGENTS.md from it on first run, reading the main
  # workspace copy first. Deploy both paths through ownedFiles as regular files
  # so neither copy drifts. Plain markdown, no frontmatter. It carries the
  # house style the same way the Pi and OpenCode system prompts do.
  moltisGlobalInstructions = readFileTrim ../moltis/AGENTS.md;
  moltisInstructions = moltisGlobalInstructions + "\n\n" + compose.houseStyleBody + "\n";
  moltisToolsContext = config.agentic.moltis.toolsContext;
  moltisToolsEnvironment = ''
    ## Host Environment

    Home: `${moltisToolsContext.homeDirectory}`. Platform: `${moltisToolsContext.platform}`. System: `${moltisToolsContext.system}`.
    Main provider: `${moltisToolsContext.provider}`. Main model: `${moltisToolsContext.mainModel}`.
    Auxiliary model: `${moltisToolsContext.auxiliaryModel}`.
    MCP transport: `mcporter` through `exec`. Configuration: `${moltisToolsContext.mcporterConfig}` (`MCPORTER_CONFIG`).
    Preserve these native management denies in spawn `deny_tools`: ${
      lib.concatStringsSep ", " (map (name: "`${name}`") moltisToolsContext.nativeMcpManagementTools)
    }.
    Configured MCP servers: ${
      lib.concatStringsSep ", " (map (name: "`${name}`") moltisToolsContext.mcpServers)
    }.
    ${
      if lib.elem "linear" moltisToolsContext.mcpServers then
        "Linear is configured on this host."
      else
        "Linear is intentionally not configured on this host. Its absence is not a recovery task."
    }
    ${lib.optionalString (moltisToolsContext.provider == "gemini") ''
      With Gemini, use one tool call per response. Do not issue parallel tool calls.
    ''}
    ${
      if moltisToolsContext.platform == "darwin" then
        ''
          Inspect the gateway with `launchctl print gui/$(id -u)/org.moltis.gateway`.
          Logs: `${moltisToolsContext.stateDirectory}/daemon.stdout.log` and `${moltisToolsContext.stateDirectory}/daemon.stderr.log`.
          Resolve Apple tools with `command -v`, `xcrun --find`, and `xcode-select -p` before use.
          Check the selected developer directory. Do not assume an Xcode installation path.
          Check the target volume's case sensitivity before relying on case-sensitive paths.
          Check the chosen Bash executable's version before using version-specific features.
          Check each command's supported flags. Do not assume GNU or BSD behaviour from the operating system alone.
        ''
      else
        ''
          Read logs with `journalctl --user -u moltis.service`.
          Linux Fence mounts `.git` read-only in protected checkouts. Do Git mutations only in an authorised maintenance checkout.
          Fence also mounts `.git/config` and `.git/hooks` read-only, including in maintenance checkouts.
          Local configuration and branch-tracking updates can fail with `Device or resource busy` because Git cannot replace the mounted configuration file.
        ''
    }
    Runtime Git identity: `${moltisToolsContext.gitName}`. Commit and tag signing are disabled in the runtime.
    Voice uses the local OpenAI-compatible Gemini shim.
    Text-to-speech model: `${moltisToolsContext.ttsModel}`. Voice: `${moltisToolsContext.ttsVoice}`.
    Speech-to-text model: `${moltisToolsContext.sttModel}`.
  '';
  moltisTools =
    lib.replaceStrings [ "@ENVIRONMENT@" ] [ moltisToolsEnvironment ] (readFileTrim ../moltis/TOOLS.md)
    + "\n";
  # Private chat replaces the compiled Guidelines section with this non-empty body.
  # Upstream seeds no GUIDELINES.md default, so unowned files remain conflicts.
  moltisGuidelines = readFileTrim ../moltis/GUIDELINES.md + "\n";
  moltisToolsLegacyHashes = [
    (builtins.hashString "sha256" moltisTools)
    "31dd18302b4e986c34dfd33bde7261918ad5112cf9136241fd2426a7e6d2fbcb"
    "385112e9ff6ce66b24c3a37326d149dd78d2a962e7dd79e512210d58b2474e79"
    "00d4680ff552af1fd714a7738dc0d3a4876cc12371f5b4133fef8ccb711ddf19"
    "88a96c0ca9f50ac4ac09e4483f3cf40b5020fff57487d970a831a2e2f17c3e04"
    "0fa75554b1208be1a3a2dd9f6e0ae920d580d4a630fe20dcf51eb6ebc396377b"
    "7098878d7dd47c5d98acf8c9a07a2fe81e0eeb557c735a673107b68510cbd6f9"
    "a5cc8d28b8453645e19f6eee1b65b5fd58855d0de4c970548fd1b7ac4ea04624"
    "616a0d0cea1cef13af4e471e9ce463039b2ddeffcdc3a41f346d9845b417dede"
    "4ea621b099941df455de110db1deda26466a11fcc3d2b036f0a2e39747c715ea"
  ];
  moltisIdentity = readFileTrim (../moltis + "/IDENTITY_${lib.toUpper moltisAgentName}.md") + "\n";
  moltisSchedule =
    if moltisAgentName == "skrye" then
      {
        agentDisplayName = "Skrye";
        dayName = "Tuesday";
        dow = "2";
      }
    else if moltisAgentName == "zannah" then
      {
        agentDisplayName = "Zannah";
        dayName = "Thursday";
        dow = "4";
      }
    else
      {
        agentDisplayName = "Traya";
        dayName = "disabled";
        dow = "0";
      };
  moltisHeartbeat =
    lib.replaceStrings
      [
        "@AGENT_NAME@"
        "@SCHEDULE_DAY_NAME@"
        "@SCHEDULE_DOW@"
      ]
      [
        moltisSchedule.agentDisplayName
        moltisSchedule.dayName
        moltisSchedule.dow
      ]
      (readFileTrim ../moltis/HEARTBEAT.md)
    + "\n";
  moltisLegacyInstructionsHash = builtins.hashString "sha256" (
    globalInstructions + "\n\n" + compose.houseStyleBody + "\n"
  );
  moltisCurrentInstructionsHash = builtins.hashString "sha256" moltisInstructions;
  moltisCurrentIdentityHash = builtins.hashString "sha256" moltisIdentity;
  moltisCurrentHeartbeatHash = builtins.hashString "sha256" moltisHeartbeat;
  moltisIdentityLegacyHashes = [
    moltisCurrentIdentityHash
    "67f9aa462e69609eff631923e0c9d5ad8f0cc537046c166d608e9582b7c29e18"
    "cca66bd3ab3ee4a3000793936fe9c3115342e9e74aa1271cc607463a57c0a358"
    "180a03c54a422909bdcb53dabe1534ea8dcde19ff6f978da1911f5d15bf821f4"
    "924884a238b7e291616b4af2cab5071765c0cfa12359a4b78fa58901d570eccf"
    "a78716a36b95031770ea9e59c74b20836a8372f5734e156ef33471b08798a9ce"
    "190b565f161dcdc430f66ea24db8acd1ebe6c4a39dd860a1564c61254db36272"
    "5fb63443e462d916dd22c10238d5034b0bfe9311df2d1fe3e88c97e77c18af1e"
    "05b4233d3e2ce0e14e6c7a8d60cdc6f41f8304a01732615481f0c430282f5e39"
    "7e0c314dce268a5ca40a70c313152dcff2f98ffb517c12769179f031e0bdeb67"
    "ddd74095bc580c6726974d26d73a08fe5db62482103f5a6bf7227fe7744555cb"
    "b60037a32303a617da4fb0d837e9b0e6fc4b3d52800875c7a5069294071cb028"
    "a63f2f59dec8eb31187a313afffbdbc2ba455d30ecad3a358d0a2cdb4e7726d5"
    "5dab0018740233f2df6674d6bc1ef1e5acf0ccc3be6fb830ff5fbfcbdc3ee603"
    "a2e3d16f6b15c2a2acea1dd40a6d9945d6fa936eff7502b4994f49ba9bb9abe2"
    "1ce22fc3176e5dfbfce0ee49a85d313d1f02a5d2ef658bf5815705734eddba4d"
    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
  ];
  moltisHeartbeatLegacyHashes = [
    moltisCurrentHeartbeatHash
    "66697375507062592480edd81db2970ec31fbaf6935191af7850dac3820d2657"
    "dbbafdb29c65e56e17602cb5abedc1a4245df6ca44a6db8826f3542f19fe7f00"
    "47518857196ee06948f428d19449542d58a99b53933f8696ae59545650d9faba"
    "47867f17983f19826f0e29d8dd19f070651a90d0894243be6d25aa951455db91"
    "c41ff92a36dec47b7f0ccd729396ac2a3c26a1767028fc21a1bb378b51b850b2"
    "31f85dd59ef0ff247b3dc3418f1e638c9b3db79c62a6a19615915203477df799"
    "e6c360758bfe646b0f64077eb12d3dac755b2a23d125e64ba1dc8712a2d6dd38"
    "32e471e042008cddac29dcddb12162a079c108e23befa5919c808409bbf4203e"
    "dea30de289a819243d2b12862889c605d05a1fedaf7e59606ccfe734ee8644e5"
    "0cc55f96520a8e1a6db049117736dea6b603daf7fdfc2874ea93f388b1eaa8d8"
    "ff0f0a51d965c0173b915c140ce7deb2965a1ebe892583ee4e2efab4d5aa1c11"
    "1ffcb86666b1282e55482ebda9278eaceed8104a9ed5c268cd885618a91e4c12"
    "33d0858f09b665ce79b076f71196f7d00a84debdc89d19c6b7af44dfea2c6111"
    "7ab30c7f0ad920e3174dca1fb5cd30c8774eaf8ad46a9febc1c3070af4b0b123"
    "e0a269284acaee25e099759569259b3c194212a9837e4a94b977a43deae7f476"
    "350523c09ee47d15c880d3ed280deca5ebc28b196140dc9d188353efe3d758af"
    "ed164d29077d19de1680b8435290924a47842ea1f4bc3e9c6d4bf8b38673a481"
    "279100f3b2209a9334c0ac764fad8540d79ce7187e45163412e24eb6be44970f"
    "f5fbea7130a450caa5acdedadce24aa16a08d4bc2ed42c7ed056612cb790bf5d"
    "2a637af01a613be9b3e6566acf00e2e03573d56cdd30a35c563506a1ba3c4704"
    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
  ];

  # Recover ownership of Moltis-seeded default workspace files (AGENTS.md,
  # SOUL.md, IDENTITY.md, and HEARTBEAT.md in ~/.moltis and ~/.moltis/agents/main)
  # and prune any leftover /nix/store symlinks under ~/.moltis/skills before
  # assistantOwnedFiles runs.
  moltisBootstrapScript = pkgs.writeText "moltis-assistant-bootstrap.py" ''
    import hashlib
    import json
    import os
    from pathlib import Path
    import stat
    import tempfile

    moltis_root = Path(${builtins.toJSON "${config.home.homeDirectory}/.moltis"})
    state_dir = Path(${builtins.toJSON "${config.xdg.stateHome}/agentic/assistants"})
    bootstrap_path = state_dir / "bootstrap.json"
    manifest_path = state_dir / "manifest.json"
    legacy_hashes = {
        moltis_root / "AGENTS.md": {
            "9ad67614f503e1268087081c54dda04ba77a9db1a915bdcaf95fd8793599c33e",
            "4210d71edfc6902e037c6592f0933a6c4929970bc3cf20cad9cce16be652c2de",
            ${builtins.toJSON moltisLegacyInstructionsHash},
            ${builtins.toJSON moltisCurrentInstructionsHash},
            "54a3478947051b7ceaa314f28105001e7d6685c468e9cb3d6c94925be0e7b27c",
            "cfd44ea95c8a70f493723bb401f234cf0a28d18eb7f80cb8a60a248a997af053",
            "028d2d6269fe570dea3c461de1da18479c3184a1f7d1699cd761c8319a5edb85",
            "e2e457bdbe915fac3aa33513b9c6a541501e9b82b38c43131cfc41c2e6032ed7",
            "4b28f77dbdcfb4fb650e8e4624d51c094057901f0a9549603cc5ca6a19183512",
            "b49b0d17217e3362d3095907f33f9ca2765e7465095cdc08d44a0ad5470679ea",
            "9dd888f8a07009f4bccc05149a7117819887aa87a49e7be7f8788d4c5ae87b02",
            "f5986e6d8ffd5168a0e00cc4d39b2619e836f56313c0224b5e855872f857a363",
        },
        moltis_root / "TOOLS.md": set(${builtins.toJSON moltisToolsLegacyHashes}),
        moltis_root / "agents/main/TOOLS.md": set(${builtins.toJSON moltisToolsLegacyHashes}),
        moltis_root / "agents/main/AGENTS.md": {
            "9ad67614f503e1268087081c54dda04ba77a9db1a915bdcaf95fd8793599c33e",
            "4210d71edfc6902e037c6592f0933a6c4929970bc3cf20cad9cce16be652c2de",
            ${builtins.toJSON moltisLegacyInstructionsHash},
            ${builtins.toJSON moltisCurrentInstructionsHash},
            "54a3478947051b7ceaa314f28105001e7d6685c468e9cb3d6c94925be0e7b27c",
            "cfd44ea95c8a70f493723bb401f234cf0a28d18eb7f80cb8a60a248a997af053",
            "028d2d6269fe570dea3c461de1da18479c3184a1f7d1699cd761c8319a5edb85",
            "e2e457bdbe915fac3aa33513b9c6a541501e9b82b38c43131cfc41c2e6032ed7",
            "4b28f77dbdcfb4fb650e8e4624d51c094057901f0a9549603cc5ca6a19183512",
            "b49b0d17217e3362d3095907f33f9ca2765e7465095cdc08d44a0ad5470679ea",
            "9dd888f8a07009f4bccc05149a7117819887aa87a49e7be7f8788d4c5ae87b02",
            "f5986e6d8ffd5168a0e00cc4d39b2619e836f56313c0224b5e855872f857a363",
        },
        moltis_root / "SOUL.md": {
            "36ea5d9157979ce51cac0730f4fc4402bbe6944ea8f8e30cfca2ea316e7b7e40",
            "95c467f710183b2c0397c29ec4ef886bb723671a39ee767dc4d59165f723b68f",
        },
        moltis_root / "agents/main/SOUL.md": {
            "36ea5d9157979ce51cac0730f4fc4402bbe6944ea8f8e30cfca2ea316e7b7e40",
            "95c467f710183b2c0397c29ec4ef886bb723671a39ee767dc4d59165f723b68f",
        },
        moltis_root / "IDENTITY.md": set(${builtins.toJSON moltisIdentityLegacyHashes}),
        moltis_root / "agents/main/IDENTITY.md": set(${builtins.toJSON moltisIdentityLegacyHashes}),
        moltis_root / "HEARTBEAT.md": set(${builtins.toJSON moltisHeartbeatLegacyHashes}),
        moltis_root / "agents/main/HEARTBEAT.md": set(${builtins.toJSON moltisHeartbeatLegacyHashes}),
    }


    def is_store_symlink(path):
        if not path.is_symlink():
            return False
        target = Path(os.readlink(path))
        return (
            target.is_absolute()
            and ".." not in target.parts
            and target.is_relative_to("/nix/store")
        )


    if not any(parent.is_symlink() for parent in (moltis_root, *moltis_root.parents)):
        for path in legacy_hashes:
            if not any(parent.is_symlink() for parent in path.parents) and is_store_symlink(path):
                path.unlink()
        skills_dir = moltis_root / "skills"
        if skills_dir.is_dir() and not skills_dir.is_symlink():
            for root, dirnames, filenames in os.walk(
                skills_dir, topdown=False, followlinks=False
            ):
                root_path = Path(root)
                for name in [*filenames, *dirnames]:
                    candidate = root_path / name
                    if is_store_symlink(candidate):
                        candidate.unlink()
                if root_path != skills_dir and not root_path.is_symlink():
                    try:
                        root_path.rmdir()
                    except OSError:
                        pass

    verified = {}
    for path, allowed_hashes in legacy_hashes.items():
        if any(parent.is_symlink() for parent in path.parents):
            continue
        try:
            info = path.lstat()
        except FileNotFoundError:
            continue
        if stat.S_ISREG(info.st_mode):
            digest = hashlib.sha256(path.read_bytes()).hexdigest()
            if digest in allowed_hashes:
                verified[str(path)] = {"kind": "file", "sha256": digest}

    if verified and not any(
        parent.is_symlink()
        for parent in (state_dir, *state_dir.parents)
    ):
        def write_private_json(target_path, payload, indent=None):
            fd, temporary = tempfile.mkstemp(
                prefix=f".{target_path.name}-", dir=state_dir
            )
            try:
                with os.fdopen(fd, "w") as handle:
                    os.fchmod(handle.fileno(), 0o600)
                    json.dump(payload, handle, indent=indent, sort_keys=indent is None)
                    handle.write("\n")
                os.replace(temporary, target_path)
            finally:
                if os.path.exists(temporary):
                    os.unlink(temporary)

        state_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
        os.chmod(state_dir, 0o700)
        data = {"version": 1, "files": {}, "directories": []}
        if bootstrap_path.exists():
            info = bootstrap_path.lstat()
            if (
                not stat.S_ISREG(info.st_mode)
                or info.st_uid != os.getuid()
                or stat.S_IMODE(info.st_mode) != 0o600
            ):
                raise ValueError(
                    "Existing bootstrap must be a private regular file owned by the current user"
                )
            loaded = json.loads(bootstrap_path.read_text())
            if (
                not isinstance(loaded, dict)
                or loaded.get("version") != 1
                or not isinstance(loaded.get("files"), dict)
            ):
                raise ValueError("Invalid existing bootstrap manifest")
            data = loaded

        manifest = None
        if manifest_path.exists():
            info = manifest_path.lstat()
            if (
                not stat.S_ISREG(info.st_mode)
                or info.st_uid != os.getuid()
                or stat.S_IMODE(info.st_mode) != 0o600
            ):
                raise ValueError(
                    "Existing manifest must be a private regular file owned by the current user"
                )
            manifest = json.loads(manifest_path.read_text())
            if (
                not isinstance(manifest, dict)
                or manifest.get("version") != 1
                or not isinstance(manifest.get("files"), dict)
            ):
                raise ValueError("Invalid existing ownership manifest")

        data["files"].update(verified)
        write_private_json(bootstrap_path, data)
        if manifest is not None:
            manifest["files"].update(verified)
            write_private_json(manifest_path, manifest, indent=2)
  '';

  # Moltis agent presets are markdown files under ~/.moltis/agents/ with YAML
  # frontmatter. AgentFrontmatter in Moltis (crates/config/src/agent_defs.rs)
  # has no `description` field. `theme` stays unset, because Moltis renders it
  # as "Your style is {theme}." and a description reads badly there. The body
  # becomes the preset's
  # `system_prompt_suffix`. Deployment stays file by file because Moltis
  # writes runtime agent workspaces into ~/.moltis/agents/.
  moltisAgentPrompt =
    name:
    let
      agentPath = ./agents + "/${name}";
      body = lib.concatStringsSep "\n\n" [
        (compose.readBody (agentPath + "/prompt.md"))
        compose.leafWorkerContract
        ''
          ## Shared safety rules

          Read the applicable project instructions before work in that project.
          Preserve unrelated changes. Do not delete files or backups without explicit consent.
          Do not change external state without explicit authority in the task packet.
          Do not expose secrets, tokens, or credentials.
          Use read, edit, and write for files. Use current reference tools for technical documentation.
          ${moltisToolsContext.mcpInstructions}
          Load required skills before dependent work. Loading a skill grants no additional authority.
        ''
        compose.houseStyleBody
      ];
    in
    "---\nname: ${name}\ndeny_tools: ${lib.concatStringsSep ", " moltisToolsContext.nativeMcpManagementTools}\n---\n\n${body}\n";

  moltisAgentFiles = lib.mapAttrs' (name: _: {
    name = "${config.home.homeDirectory}/.moltis/agents/${name}.md";
    value.text = moltisAgentPrompt name;
  }) codingAgentDirs;

  # Moltis discovers personal skills one level deep under ~/.moltis/skills/,
  # and `read_skill` (crates/tools/src/skill_tools/read_ops.rs) rejects
  # symlinked skill directories and symlinked sidecar files outside the
  # canonical skill directory. Every Moltis skill file therefore deploys
  # through `ownedFiles` as a regular file (`kind = "file"`).
  moltisSkills = compose.composeSkillsFor "moltis";
  listFilesRecursive =
    dir:
    lib.concatLists (
      lib.mapAttrsToList (
        name: type:
        if name == "header.toml" then
          [ ]
        else if type == "directory" then
          map (rel: "${name}/${rel}") (listFilesRecursive (dir + "/${name}"))
        else
          [ name ]
      ) (builtins.readDir dir)
    );
  moltisSkillExtraPaths =
    name: skill:
    lib.concatLists (
      lib.mapAttrsToList (
        entryName: entryType:
        if entryType == "directory" then
          map (relPath: "${entryName}/${relPath}") (listFilesRecursive (./skills + "/${name}/${entryName}"))
        else
          [ entryName ]
      ) (skill.extras or { })
    );

  # Moltis has built-in slash commands only, and no user-defined command
  # surface, so selected commands deploy as skills, mirroring Moltis' own
  # importer (import-core create_skill_from_command). An entry qualifies only
  # when its command.toml proves `caller-context = true` (the body runs in the
  # caller's context, so no dispatch wrapper is needed), its body assumes no
  # tooling that Moltis lacks, and every command or skill that its body names
  # also exists on Moltis.
  # Body inspection proved these nine: each is a conversational or context
  # command that only references projected skills. Secret commands
  # (draft-self-review, gather-review-data, review-open-source-attestation)
  # and dispatch-bound commands stay unmapped.
  moltisCommandAllowlist = [
    "ack"
    "ahem"
    "ask"
    "call"
    "clarify-plan"
    "gist"
    "handover-fresh"
    "oi"
    "ready"
  ];

  # Render one allowlisted command as a Moltis skill. composeWithFrontmatter
  # is not exported, so the frontmatter wrapper is built inline the way
  # composeCodexCommandSkillFromPrompt does. The description comes from the
  # validated command.toml header rather than the importer's lossy
  # first-paragraph heuristic.
  mkMoltisCommandSkill =
    cmdName:
    let
      entry = compose.commandRegistry.${cmdName};
      description = entry.header.common.description;
    in
    ''
      ---
      name: ${builtins.toJSON cmdName}
      description: ${builtins.toJSON description}
      ---

      <!-- Imported from: agentic command ${cmdName} -->

      ${compose.readBody (entry.path + "/command.md")}
    '';

  # Collision guard for the flat ~/.moltis/skills/ namespace. The deployed
  # names are exactly the project skills (moltisSkills), the secret skills
  # (secretSkillList, deployed from sops templates), the Chainguard skills
  # (deployed from ~/Chainguard/.agents/ when present), and the command-derived
  # skills from the allowlist. Secret commands never map, so the allowlist is
  # the only command source.
  moltisCommandSources =
    map (name: {
      inherit name;
      source = "skill: ${name}";
    }) (builtins.attrNames moltisSkills)
    ++ map (entry: {
      inherit (entry) name;
      source = "skill: ${entry.name}";
    }) secretSkillList
    ++ [
      {
        name = "self-review";
        source = "chainguard-skill: self-review";
      }
    ]
    ++ map (cmdName: {
      name = cmdName;
      source = "command: ${cmdName}";
    }) moltisCommandAllowlist;
  moltisCommandCollisionCheck = compose.assertNoCommandCollisions {
    context = "Moltis skills (~/.moltis/skills/)";
    sources = moltisCommandSources;
  };

  # Force the collision check before assembling the Moltis skill entries in
  # `ownedFiles`. The `seq` forces evaluation of `moltisCommandCollisionCheck`,
  # which either returns `true` or throws with the colliding name and source
  # paths.
  moltisOwnedFiles = builtins.seq moltisCommandCollisionCheck (
    (map
      (
        path:
        (ownedFile path moltisTools)
        // {
          source = builtins.toFile "moltis-TOOLS.md" moltisTools;
        }
      )
      [
        "${config.home.homeDirectory}/.moltis/TOOLS.md"
        "${config.home.homeDirectory}/.moltis/agents/main/TOOLS.md"
      ]
    )
    ++
      map
        (
          path:
          (ownedFile path moltisGuidelines)
          // {
            source = builtins.toFile "moltis-GUIDELINES.md" moltisGuidelines;
          }
        )
        [
          "${config.home.homeDirectory}/.moltis/docs/moltis/GUIDELINES.md"
          "${config.home.homeDirectory}/.moltis/agents/main/GUIDELINES.md"
        ]
    ++
      map
        (
          path:
          (ownedFile path moltisInstructions)
          // {
            source = builtins.toFile "moltis-AGENTS.md" moltisInstructions;
          }
        )
        [
          "${config.home.homeDirectory}/.moltis/AGENTS.md"
          "${config.home.homeDirectory}/.moltis/agents/main/AGENTS.md"
        ]
    ++ [
      (ownedFile "${config.home.homeDirectory}/.moltis/IDENTITY.md" moltisIdentity)
      (ownedFile "${config.home.homeDirectory}/.moltis/agents/main/IDENTITY.md" moltisIdentity)
    ]
    ++
      map
        (
          path:
          (ownedFile path moltisHeartbeat)
          // {
            source = builtins.toFile "moltis-HEARTBEAT.md" moltisHeartbeat;
          }
        )
        [
          "${config.home.homeDirectory}/.moltis/HEARTBEAT.md"
          "${config.home.homeDirectory}/.moltis/agents/main/HEARTBEAT.md"
        ]
    ++ lib.concatLists (
      lib.mapAttrsToList (
        name: skill:
        [
          (ownedFile "${config.home.homeDirectory}/.moltis/skills/${name}/SKILL.md" skill.content)
        ]
        ++ map (relPath: {
          path = "${config.home.homeDirectory}/.moltis/skills/${name}/${relPath}";
          source = "${skill.path}/${relPath}";
          kind = "file";
          mode = "0600";
        }) (moltisSkillExtraPaths name skill)
      ) moltisSkills
    )
    ++ map (
      cmdName:
      ownedFile "${config.home.homeDirectory}/.moltis/skills/${cmdName}/SKILL.md" (
        mkMoltisCommandSkill cmdName
      )
    ) moltisCommandAllowlist
  );

  # ============ SKILLS ============

  # composeSkills returns { name = { content; path; extras; }; ... }
  # where `extras` enumerates sibling files and subdirectories alongside
  # SKILL.md (e.g. references/, rules/, metadata.json) that must be deployed
  # for the skill to function.
  skills = compose.composeSkillsFor "codex";
  claudeSkills = compose.composeSkillsFor "claude";
  opencodeSkills = compose.composeSkillsFor "opencode";
  piSkills = compose.composeSkillsFor "pi";
  antigravitySkills = compose.composeSkillsFor "antigravity";

  # Codex's activation script expects { name = "SKILL.md content"; ... } so
  # it can merge in command-derived skill texts. Project skills only.
  skillContents = lib.mapAttrs (_: skill: skill.content) skills;
  antigravitySkillContents = lib.mapAttrs (_: skill: skill.content) antigravitySkills;

  # Generate home.file entries for Claude Code skills.
  # Symlink the entire skill directory so SKILL.md plus all supporting files
  # and subdirectories (references/, rules/, metadata.json, ...) deploy as
  # a single tree under ~/.claude/skills/<name>/.
  mkClaudeSkillFiles = lib.mapAttrs' (name: skill: {
    name = "${config.home.homeDirectory}/.claude/skills/${name}";
    value.source = skill.path;
  }) claudeSkills;

  # Generate home.file entries for OpenCode skills.
  # Same approach: symlink the whole skill directory under
  # ${XDG_CONFIG_HOME}/opencode/skills/<name>/.
  mkOpencodeSkillFiles = lib.mapAttrs' (name: skill: {
    name = "${config.xdg.configHome}/opencode/skills/${name}";
    value.source = skill.path;
  }) opencodeSkills;

  # Collect all Codex agent name -> TOML content pairs.
  # codex-rs discovers agent roles by scanning the agents/ directory for .toml
  # files using file_type().is_file(), which returns false for symlinks on Linux.
  # home.file creates symlinks, so agents written via home.file are invisible.
  # Content is written as real files via the activation script below.
  codexAgents = lib.mapAttrs (name: _: compose.composeCodexAgent name) codingAgentDirs;

  # Build a Codex skill file (SKILL.md) for a command.
  # Custom prompt support was removed from codex-rs in March 2026. Commands
  # are instead deployed as skills under $CODEX_HOME/skills/ and invoked with
  # $skill-name in the TUI. Each skill requires name and description frontmatter.
  # For agent-bound commands the generated skill instructs the parent thread
  # to call `spawn_agent` with the selected agent as `agent_type`, preserving
  # the coordinator and isolating the task in a fresh sub-thread. The agent's
  # persona is therefore resolved at runtime by Codex's agent role config, not
  # embedded in the skill body. Set compose.caller-context to keep the
  # caller's context without a launch wrapper.
  # The skill name itself is the bare command name, matching the Pi prompt
  # convention. The `codexCommandCollisionCheck` below guards the full native
  # and command-derived skill namespace.
  mkCodexSkillFromPrompt = compose.composeCodexCommandSkillFromPrompt;
  mkCodexSkillText = skillName: _cmdPath: compose.composeCodexCommandSkill skillName;

  # Collision guard for the Codex skill namespace. Codex loads every skill
  # from `$CODEX_HOME/skills/<name>/SKILL.md`, so the keyspace is the union
  # of native skills and command-derived skills.
  # Project skills have no single source path, so a synthetic `skill:<name>`
  # identifier is used in the throw message to make the origin obvious. Secret
  # skills are absent from `skillContents`, so they are listed separately;
  # without them a command could silently overwrite a secret skill's directory.
  chainguardAgentsDir = "${config.home.homeDirectory}/Chainguard/.agents";
  chainguardCommands = [
    "draft-self-review"
    "gather-review-data"
    "review-open-source-attestation"
  ];
  chainguardSkillFiles = [
    "skills/self-review/SKILL.md"
    "skills/self-review/references/cycle-mechanics.md"
  ];

  codexCommandSources =
    lib.mapAttrsToList (name: _: {
      inherit name;
      source = "skill: ${name}";
    }) skillContents
    ++ map (entry: {
      inherit (entry) name;
      source = "skill: ${entry.name}";
    }) secretSkillList
    ++ [
      {
        name = "self-review";
        source = "chainguard-skill: self-review";
      }
    ]
    ++ map (name: {
      inherit name;
      source = "chainguard-command: ${name}";
    }) chainguardCommands
    ++ compose.commandSources;
  codexCommandCollisionCheck = compose.assertNoCommandCollisions {
    context = "Codex skills (~/.codex/skills/)";
    sources = codexCommandSources;
  };

  publicCommandRegistry = lib.filterAttrs (_: entry: !entry.secret) compose.commandRegistry;

  # OpenCode command-derived skills share ~/.config/opencode/skills/ with the
  # reusable, secret, and Chainguard skills, so guard that namespace as Codex does.
  opencodeCommandSkillSources =
    lib.mapAttrsToList (name: _: {
      inherit name;
      source = "skill: ${name}";
    }) opencodeSkills
    ++ map (entry: {
      inherit (entry) name;
      source = "skill: ${entry.name}";
    }) secretSkillList
    ++ [
      {
        name = "self-review";
        source = "chainguard-skill: self-review";
      }
    ]
    ++ compose.commandSources;
  opencodeCommandSkillCollisionCheck = compose.assertNoCommandCollisions {
    context = "OpenCode skills (~/.config/opencode/skills/)";
    sources = opencodeCommandSkillSources;
  };
  mkOpencodeCommandSkillFiles = builtins.seq opencodeCommandSkillCollisionCheck (
    lib.mapAttrs' (cmdName: _: {
      name = "${config.xdg.configHome}/opencode/skills/${cmdName}/SKILL.md";
      value.text = compose.composeOpenCodeCommandSkill cmdName;
    }) publicCommandRegistry
  );
  codexSkills = builtins.seq codexCommandCollisionCheck (
    skillContents
    // lib.mapAttrs (cmdName: entry: mkCodexSkillText cmdName entry.path) publicCommandRegistry
  );

  # ============ ANTIGRAVITY ============

  # Antigravity enforces a 24 KB single-file rule cap on global instructions.
  antigravityRawInstructions = lib.concatStringsSep "\n\n" [
    globalInstructions
    "## Antigravity worker reports\n\n${lib.trim compose.antigravityWorkerReport}"
    (compose.houseStyleBody + "\n")
  ];
  antigravityInstructions =
    if builtins.stringLength antigravityRawInstructions <= 24000 then
      antigravityRawInstructions
    else
      throw "Antigravity global instructions (${toString (builtins.stringLength antigravityRawInstructions)} bytes) exceed the 24,000-byte single-file rule cap.";

  antigravityAgents = lib.mapAttrs (name: _: compose.composeAgent "antigravity" name) codingAgentDirs;

  antigravityCommandSources =
    lib.mapAttrsToList (name: _: {
      inherit name;
      source = "skill: ${name}";
    }) antigravitySkillContents
    ++ map (entry: {
      inherit (entry) name;
      source = "skill: ${entry.name}";
    }) secretSkillList
    ++ [
      {
        name = "self-review";
        source = "chainguard-skill: self-review";
      }
    ]
    ++ map (name: {
      inherit name;
      source = "chainguard-command: ${name}";
    }) chainguardCommands
    ++ compose.commandSources;
  antigravityCommandCollisionCheck = compose.assertNoCommandCollisions {
    context = "Antigravity skills (~/.gemini/config/skills/)";
    sources = antigravityCommandSources;
  };

  antigravityAllSkills = builtins.seq antigravityCommandCollisionCheck (
    antigravitySkillContents
    // lib.mapAttrs (cmdName: _: compose.composeAntigravityCommandSkill cmdName) publicCommandRegistry
  );

  ownedFile = path: content: {
    inherit path;
    kind = "file";
    source = toString (pkgs.writeText (builtins.baseNameOf path) content);
    mode = "0600";
  };

  antigravityOwnedFiles = [
    (ownedFile "${geminiDir}/AGENTS.md" antigravityInstructions)
  ]
  ++ lib.mapAttrsToList (
    name: content: ownedFile "${antigravityConfigDir}/agents/${name}.md" content
  ) antigravityAgents
  ++ lib.concatLists (
    lib.mapAttrsToList (
      name: content:
      [ (ownedFile "${antigravityConfigDir}/skills/${name}/SKILL.md" content) ]
      ++ lib.mapAttrsToList (entryName: _: {
        path = "${antigravityConfigDir}/skills/${name}/${entryName}";
        source = "${antigravitySkills.${name}.path}/${entryName}";
        kind = "symlink";
      }) (antigravitySkills.${name}.extras or { })
    ) antigravityAllSkills
  );

  codexOwnedFiles = [
    (ownedFile "${codexDir}/AGENTS.md" (globalInstructions + "\n"))
  ]
  ++ lib.mapAttrsToList (
    name: content: ownedFile "${codexDir}/agents/${name}.toml" content
  ) codexAgents
  ++ lib.concatLists (
    lib.mapAttrsToList (
      name: content:
      [ (ownedFile "${codexDir}/skills/${name}/SKILL.md" content) ]
      ++ lib.mapAttrsToList (entryName: _: {
        path = "${codexDir}/skills/${name}/${entryName}";
        source = "${skills.${name}.path}/${entryName}";
        kind = "symlink";
      }) (skills.${name}.extras or { })
    ) codexSkills
  );

  codexSecretOwnedFiles =
    map (
      entry:
      let
        inherit (entry) cmdName;
      in
      {
        path = "${codexDir}/skills/${cmdName}/SKILL.md";
        source = config.sops.secrets.${entry.info.key}.path;
        prefix = mkCodexSkillFromPrompt cmdName "";
        kind = "file";
        mode = "0600";
      }
    ) secretCommandList
    ++ lib.concatMap (
      entry:
      let
        file = key: relativePath: {
          path = "${codexDir}/skills/${entry.name}/${relativePath}";
          source = config.sops.secrets.${key}.path;
          kind = "file";
          mode = "0600";
        };
      in
      [ (file entry.key "SKILL.md") ] ++ map (support: file support.key support.path) entry.supportFiles
    ) secretSkillList;

  secretTemplates = secretCommandTemplates // secretSkillTemplates;
  secretOwnedFiles =
    lib.mapAttrsToList (
      name: template:
      let
        isRegularFile =
          lib.hasPrefix "assistant-moltis-skill-" name || lib.hasPrefix "assistant-antigravity-" name;
      in
      {
        inherit (template) path;
        source = config.sops.templates.${name}.path;
        kind = if isRegularFile then "file" else "symlink";
      }
      // lib.optionalAttrs isRegularFile {
        mode = "0600";
      }
    ) secretTemplates
    ++ moltisSoulOwnedFiles;

  optionalSymlink = path: source: {
    inherit path source;
    kind = "symlink";
    optional = true;
  };
  optionalFile = path: source: {
    inherit path source;
    kind = "file";
    mode = "0600";
    optional = true;
  };

  chainguardClientOwnedFiles =
    lib.optionals config.programs.claude-code.enable (
      map (
        cmdName:
        optionalSymlink (secretClaudePath cmdName) "${chainguardAgentsDir}/claude/commands/${cmdName}.md"
      ) chainguardCommands
      ++ map (
        relPath:
        optionalSymlink "${config.home.homeDirectory}/.claude/${relPath}" "${chainguardAgentsDir}/${relPath}"
      ) chainguardSkillFiles
    )
    ++ lib.optionals config.programs.opencode.enable (
      map (
        cmdName:
        optionalSymlink (secretOpencodePath cmdName) "${chainguardAgentsDir}/opencode/commands/${cmdName}.md"
      ) chainguardCommands
      ++ map (
        relPath:
        optionalSymlink "${config.xdg.configHome}/opencode/${relPath}" "${chainguardAgentsDir}/${relPath}"
      ) chainguardSkillFiles
    )
    ++ lib.optionals piEnabled (
      map (
        cmdName: optionalSymlink (secretPiPath cmdName) "${chainguardAgentsDir}/pi/prompts/${cmdName}.md"
      ) chainguardCommands
      ++ map (
        relPath:
        optionalSymlink "${config.home.homeDirectory}/.pi/agent/${relPath}" "${chainguardAgentsDir}/${relPath}"
      ) chainguardSkillFiles
    )
    ++ lib.optionals moltisEnabled (
      map (
        relPath:
        optionalFile "${config.home.homeDirectory}/.moltis/${relPath}" "${chainguardAgentsDir}/${relPath}"
      ) chainguardSkillFiles
    )
    ++ lib.optionals antigravityEnabled (
      map (
        cmdName:
        optionalFile (secretAntigravityPath cmdName) "${chainguardAgentsDir}/antigravity/skills/${cmdName}/SKILL.md"
      ) chainguardCommands
      ++ map (
        relPath: optionalFile "${antigravityConfigDir}/${relPath}" "${chainguardAgentsDir}/${relPath}"
      ) chainguardSkillFiles
    );

  chainguardCodexOwnedFiles =
    lib.concatMap (cmdName: [
      (optionalFile "${codexDir}/skills/${cmdName}/SKILL.md" "${chainguardAgentsDir}/codex/skills/${cmdName}/SKILL.md")
      (optionalFile "${codexDir}/skills/${cmdName}/agents/openai.yaml" "${chainguardAgentsDir}/codex/skills/${cmdName}/agents/openai.yaml")
    ]) chainguardCommands
    ++ map (
      relPath: optionalFile "${codexDir}/${relPath}" "${chainguardAgentsDir}/${relPath}"
    ) chainguardSkillFiles;

  ownedFiles =
    lib.optionals config.programs.codex.enable (
      codexOwnedFiles ++ codexSecretOwnedFiles ++ chainguardCodexOwnedFiles
    )
    ++ lib.optionals antigravityEnabled antigravityOwnedFiles
    ++ lib.optionals moltisEnabled moltisOwnedFiles
    ++ secretOwnedFiles
    ++ chainguardClientOwnedFiles;
  ownedDeployment = import ./owned-deployment.nix {
    inherit
      config
      lib
      pkgs
      ownedFiles
      ;
    # The moltis secret-skill sops templates deploy under ~/.moltis/skills/,
    # so the moltis root joins the spec only when the moltis gate is active;
    # hosts without the deployment keep the previous root set.
    extraRoots = [
      "${config.home.homeDirectory}/.gemini"
    ]
    ++ lib.optionals moltisEnabled [ "${config.home.homeDirectory}/.moltis" ];
    requiresSecrets =
      secretOwnedFiles != [ ] || (config.programs.codex.enable && codexSecretOwnedFiles != [ ]);
  };
in
{
  options.agentic.assistants.moltis.heartbeatHash = lib.mkOption {
    type = lib.types.str;
    internal = true;
    readOnly = true;
    default = moltisCurrentHeartbeatHash;
    description = "SHA-256 digest of the rendered per-host Moltis HEARTBEAT.md.";
  };
  options.agentic.assistants.ownedSpec = lib.mkOption {
    type = lib.types.attrs;
    internal = true;
    description = "Desired assistant files and permitted ownership roots.";
  };
  options.agentic.assistants.requiresSecrets = lib.mkOption {
    type = lib.types.bool;
    internal = true;
    description = "Whether assistant deployment requires a successful secret refresh.";
  };
  options.agentic.assistants.opencode.providerRouterMap = lib.mkOption {
    type = lib.types.attrsOf (lib.types.attrsOf lib.types.str);
    default = { };
    internal = true;
    description = "Exact provider and model routes for the local OpenCode task plugin.";
  };
  options.agentic.assistants.opencode.providerRouterVariantMap = lib.mkOption {
    type = lib.types.attrsOf (lib.types.attrsOf lib.types.str);
    default = { };
    internal = true;
    description = "Per-agent provider->variant map for the local OpenCode task plugin, as a sidecar to providerRouterMap.";
  };
  options.agentic.assistants.pi = {
    homeFiles = lib.mkOption {
      type = lib.types.attrs;
      default = { };
      internal = true;
      description = "Home Manager file entries for Pi Agent assistant resources.";
    };
    providerRouterMap = lib.mkOption {
      type = lib.types.attrsOf (lib.types.attrsOf lib.types.str);
      default = { };
      internal = true;
      description = "Per-agent provider->modelId map read from header.toml routing.pi. Consumed by the local pi-provider-router extension.";
    };
    providerRouterThinkingMap = lib.mkOption {
      type = lib.types.attrsOf (lib.types.attrsOf lib.types.str);
      default = { };
      internal = true;
      description = "Per-agent provider->thinking-level map read from header.toml routing.pi. Consumed by the local pi-provider-router extension as a sidecar to providerRouterMap.";
    };
  };

  config = {
    agentic.assistants.opencode.providerRouterMap = opencodeProviderRouterMap;
    agentic.assistants.opencode.providerRouterVariantMap = opencodeProviderRouterVariantMap;
    agentic.assistants.ownedSpec = ownedDeployment.spec;
    agentic.assistants.requiresSecrets = ownedDeployment.requiresSecrets;
    # Report whether Antigravity, OpenCode, and Pi carry the house style in
    # their system prompt. None has an output-style mechanism, so the carriage
    # is the append to their global instructions below. The flag is read back
    # from the composed text rather than assumed: drop the append and the
    # Communication Rules tripwire falls back to injecting the full rules on a
    # fresh context.
    agentic.houseStyle.inSystemPrompt = {
      antigravity = antigravityEnabled && carriesHouseStyle antigravityInstructions;
      opencode = config.programs.opencode.enable && carriesHouseStyle opencodeInstructions;
      pi = piEnabled && carriesHouseStyle piHomeFiles.".pi/agent/AGENTS.md".text;
    };

    agentic.assistants.pi = {
      homeFiles = piHomeFiles;
      providerRouterMap = piProviderRouterMap;
      providerRouterThinkingMap = piProviderRouterThinkingMap;
    };

    # Render secrets privately before the ownership helper installs client files.
    sops = {
      secrets = secretCommandSecrets // secretSkillSecrets // moltisSoulSecrets;
      templates =
        lib.mapAttrs (_: template: builtins.removeAttrs template [ "path" ]) secretTemplates
        // moltisSoulTemplates;
    };

    home = {
      packages =
        lib.optionals
          (
            config.programs.claude-code.enable
            || config.programs.opencode.enable
            || config.programs.codex.enable
            || antigravityEnabled
            || piEnabled
            || moltisEnabled
          )
          [
            pkgs.modern-web-guidance
            pkgs.python3
          ];

      file = lib.mkMerge [
        (lib.mkIf (noughtyLib.isUser [ "martin" ]) {
          ".diagram-design/preferences".text = lib.mkDefault "profile: catppuccin-blue\n";
          ".diagram-design/profiles/catppuccin-blue.md".text = diagramProfile;
        })
        (lib.mkIf config.programs.claude-code.enable (
          {
            # Claude Code global instructions
            "${config.home.homeDirectory}/.claude/rules/instructions.md".text = claudeInstructions;

            # Claude Code output style carrying the house style.
            "${config.home.homeDirectory}/.claude/output-styles/house-style.md".text = claudeHouseStyle;
          }
          # Claude Code skill files
          // mkClaudeSkillFiles
        ))
        # OpenCode skill files
        (lib.mkIf config.programs.opencode.enable (mkOpencodeSkillFiles // mkOpencodeCommandSkillFiles))
        # Moltis agent presets
        (lib.mkIf moltisEnabled moltisAgentFiles)
      ];

      activation =
        ownedDeployment.activation
        // lib.optionalAttrs moltisEnabled {
          moltisAssistantBootstrap =
            lib.hm.dag.entryBetween
              [ "assistantOwnedFiles" ]
              [
                "writeBoundary"
                "linkGeneration"
                "captureAssistantOwnership"
              ]
              ''
                run ${pkgs.python3}/bin/python ${moltisBootstrapScript}
              '';
        };
    };

    programs = {
      claude-code = lib.mkIf config.programs.claude-code.enable {
        # Custom agents (auto-generated from agents/ directory)
        agents = claudeAgents;

        # Reusable commands (auto-generated from commands/ directories)
        commands = claudeCommands;
      };

      opencode = lib.mkIf config.programs.opencode.enable {
        # Custom agents (auto-generated from agents/ directory)
        agents = opencodeAgents;

        # Reusable commands (auto-generated from commands/ directories)
        commands = opencodeCommands;

        # Global rules
        context = opencodeInstructions;
      };
    };
  };
}
