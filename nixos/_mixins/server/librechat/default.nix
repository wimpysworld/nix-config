{
  config,
  inputs,
  lib,
  noughtyLib,
  pkgs,
  ...
}:
let
  inherit (config.noughty.network) tailNet;
  serverPython = pkgs.python3.withPackages (ps: [ ps.cryptography ]);
  sandboxPython = pkgs.python3.withPackages (
    ps: with ps; [
      beautifulsoup4
      cairosvg
      duckdb
      icalendar
      jinja2
      lxml
      markdown
      matplotlib
      mypy
      numpy
      openpyxl
      pandas
      pillow
      playwright
      pypdf
      pytest
      python-docx
      python-pptx
      pyyaml
      qrcode
      reportlab
      requests
      scipy
      seaborn
      weasyprint
    ]
  );
  sandboxTimeZone = if config.time.timeZone != null then config.time.timeZone else "UTC";
  fontconfigEtc = lib.removeSuffix "/" "${config.environment.etc.fonts.source}";
  sandboxEtc = pkgs.runCommand "librechat-sandbox-etc" { } ''
    mkdir -p "$out/fonts/2.11" "$out/nix" "$out/ssl/certs"

    cat > "$out/hosts" <<'EOF'
    127.0.0.1 localhost sandbox
    ::1 localhost sandbox
    EOF

    cat > "$out/resolv.conf" <<'EOF'
    nameserver 1.1.1.1
    nameserver 9.9.9.9
    options edns0 trust-ad
    EOF

    cat > "$out/nsswitch.conf" <<'EOF'
    passwd: files
    group: files
    hosts: files dns
    networks: files
    services: files
    protocols: files
    EOF

    ln -s ${pkgs.iana-etc}/etc/protocols "$out/protocols"
    ln -s ${pkgs.iana-etc}/etc/services "$out/services"
    ln -s ${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt "$out/ssl/certs/ca-bundle.crt"
    ln -s ${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt "$out/ssl/certs/ca-certificates.crt"
    ln -s ${pkgs.tzdata}/share/zoneinfo/${sandboxTimeZone} "$out/localtime"
    ln -s ${pkgs.tzdata}/share/zoneinfo "$out/zoneinfo"

    cat > "$out/nix/nix.conf" <<'EOF'
    experimental-features = nix-command flakes
    store = dummy://
    EOF

    ln -s ${fontconfigEtc}/fonts.conf "$out/fonts/fonts.conf"
    ln -s ${fontconfigEtc}/conf.d "$out/fonts/conf.d"
    ln -s ../fonts.conf "$out/fonts/2.11/fonts.conf"

    : > "$out/passwd"
    : > "$out/group"
  '';
  sandboxAdminGitConfig = pkgs.writeText "librechat-sandbox-gitconfig" ''
    [user]
      name = Martin Wimpress
      email = code@wimpress.io
    [init]
      defaultBranch = main
    [safe]
      directory = *
    [credential "https://github.com"]
      helper =
      helper = !gh auth git-credential
    [credential "https://gist.github.com"]
      helper =
      helper = !gh auth git-credential
  '';
  sandboxPathPackages = [
    inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.agent-browser
    pkgs.bash
    pkgs.cargo
    pkgs.chromium
    pkgs.coreutils
    pkgs.curl
    pkgs.deadnix
    pkgs.fd
    pkgs.ffmpeg-headless
    pkgs.file
    pkgs.findutils
    pkgs.fontconfig
    pkgs.gawk
    pkgs.gcc
    pkgs.gh
    pkgs.git
    pkgs.gnugrep
    pkgs.gnumake
    pkgs.gnused
    pkgs.gnutar
    pkgs.go
    pkgs.graphviz
    pkgs.gzip
    pkgs.hostname
    pkgs.imagemagick
    pkgs.jq
    pkgs.just
    pkgs.kuna-bin
    pkgs.librsvg
    pkgs.marp-cli
    pkgs.nix
    pkgs.nixfmt
    pkgs.nodejs
    pkgs.pandoc
    pkgs.pkg-config
    pkgs.poppler-utils
    pkgs.procps
    pkgs.qrencode
    pkgs.resvg
    pkgs.ripgrep
    pkgs.ruff
    pkgs.rustc
    sandboxPython
    pkgs.unstable.semgrep
    pkgs.shellcheck
    pkgs.sqlite
    pkgs.statix
    inputs.tailor.packages.${pkgs.stdenv.hostPlatform.system}.tailor
    pkgs.typst
    pkgs.unzip
    pkgs.uv
    pkgs.unstable.wrangler
    pkgs.yq-go
    pkgs.zip
  ];
  sandboxClosure = pkgs.closureInfo {
    rootPaths =
      sandboxPathPackages
      ++ [
        sandboxEtc
        sandboxAdminGitConfig
        pkgs.cacert
        pkgs.tzdata
        pkgs.iana-etc
      ]
      ++ config.fonts.packages;
  };
  librechatCodeApiKeygen = pkgs.writeShellApplication {
    name = "librechat-codeapi-keygen";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.openssl
    ];
    text = ''
      keyDir="/var/lib/librechat-codeapi-keys"
      privatePem="$keyDir/private.pem"
      privateB64="$keyDir/private.pem.b64"
      publicPem="$keyDir/public.pem"

      if [ -s "$privateB64" ] && [ -s "$publicPem" ]; then
        exit 0
      fi

      umask 077
      tmpDir="$(mktemp -d "$keyDir/.keygen.XXXXXX")"
      cleanup() {
        rm -rf "$tmpDir"
      }
      trap cleanup EXIT

      if [ -s "$privatePem" ]; then
        cp "$privatePem" "$tmpDir/private.pem"
      else
        openssl genpkey -algorithm ED25519 -out "$tmpDir/private.pem"
      fi

      openssl pkey -in "$tmpDir/private.pem" -pubout -out "$tmpDir/public.pem"
      base64 -w 0 "$tmpDir/private.pem" > "$tmpDir/private.pem.b64"

      chmod 0600 "$tmpDir/private.pem" "$tmpDir/private.pem.b64"
      chmod 0644 "$tmpDir/public.pem"

      if [ ! -s "$privatePem" ]; then
        mv -f "$tmpDir/private.pem" "$privatePem"
      fi
      mv -f "$tmpDir/private.pem.b64" "$privateB64"
      mv -f "$tmpDir/public.pem" "$publicPem"
    '';
  };
  librechatCodeSandbox = pkgs.runCommand "librechat-code-sandbox" { } ''
    PATH=${lib.makeBinPath [ serverPython ]}:$PATH \
      ${lib.getExe serverPython} ${./test-code-sandbox.py} ${./code-sandbox.py}
    ${lib.getExe pkgs.nodejs} --check ${./preload-tokens.cjs}
    ${lib.getExe pkgs.nodejs} ${./test-preload-tokens.cjs} ${./preload-tokens.cjs}
    install -Dm755 ${./code-sandbox.py} "$out/libexec/code-sandbox.py"
  '';
  registry = builtins.fromTOML (builtins.readFile ../../../../lib/registry-systems.toml);
  llamaRuntime = import ../llama-server/runtime.nix { inherit lib; };
  llamaSwapTargets = [
    {
      node = "revan";
      baseURL = "http://127.0.0.1:8080/v1";
      allowedAddress = "127.0.0.1:8080";
      models = [ "qwen3.5-9b" ];
    }
    {
      node = "skrye";
      baseURL = "http://skrye.${tailNet}:8080/v1";
      allowedAddress = "skrye.${tailNet}:8080";
      models = [ "inkling-2-mini" ];
    }
    {
      node = "zannah";
      baseURL = "http://zannah.${tailNet}:8080/v1";
      allowedAddress = "zannah.${tailNet}:8080";
      models = [ "qwen3.8-27b" ];
    }
  ];
  mkLlamaSwapEndpoint =
    {
      node,
      baseURL,
      models,
      ...
    }:
    let
      entry = registry.${node};
      runtimeModels =
        (llamaRuntime.mkRuntime {
          acceleration = entry.gpu.compute.acceleration or null;
          hostVramGiB = entry.gpu.compute.vram or 0;
        }).selectedRuntimeModels;
      exposedRoles = lib.filterAttrs (_role: model: lib.elem model.publicName models) runtimeModels;
      exposedModels = map (
        modelName:
        let
          matches = lib.filterAttrs (_role: model: model.publicName == modelName) exposedRoles;
        in
        assert lib.assertMsg (
          matches != { }
        ) "LibreChat inference host ${node} does not serve model ${modelName}";
        modelName
      ) models;
      tokenConfig = builtins.listToAttrs (
        lib.mapAttrsToList (_role: model: {
          name = model.publicName;
          value = {
            prompt = 0;
            completion = 0;
            context = model.maxContext;
          };
        }) exposedRoles
      );
    in
    {
      name = "LlamaSwap (${node})";
      apiKey = "none";
      inherit baseURL;
      customParams = {
        # Replay reasoning_content across tool turns so reasoning models keep
        # multi-turn state and KV prefix cache hits.
        includeReasoningContent = true;
      };
      models = {
        default = exposedModels;
        fetch = false;
      };
      inherit tokenConfig;
    };
  cloudflareSopsFile = ../../../../secrets + "/cloudflare.yaml";
  hasCloudflareSopsFile = builtins.pathExists cloudflareSopsFile;
  assistantsRoot = ../../../../home-manager/_mixins/agentic/assistants;
  assistantsCompose = import (assistantsRoot + "/compose.nix") {
    inherit lib pkgs;
    basePath = assistantsRoot;
    gwsEnabled = false;
  };
  mcpServerNames = [
    "exa"
    "cloudflare-docs"
    "cloudflare-api"
    "context7"
    "linear"
    "nixos"
  ];
  mcpTools = lib.concatMap (server: [
    "sys__server__sys_mcp_${server}"
    "sys__all__sys_mcp_${server}"
  ]) mcpServerNames;
  sharedMcpServerNames = [ "exa" ];
  stripFrontmatter =
    text:
    let
      lines = lib.splitString "\n" text;
      rest = lib.drop 1 lines;
      closingIndex = lib.lists.findFirstIndex (line: line == "---") null rest;
    in
    if lib.head lines == "---" && closingIndex != null then
      lib.trim (lib.concatStringsSep "\n" (lib.drop (closingIndex + 1) rest))
    else
      lib.trim text;
  binarySkillExtensions = [
    ".png"
    ".jpg"
    ".jpeg"
    ".gif"
    ".webp"
    ".ico"
    ".pdf"
    ".zip"
    ".woff"
    ".woff2"
    ".ttf"
    ".otf"
  ];
  collectSkillFiles =
    skillDir:
    let
      walk =
        prefix: dir:
        lib.concatLists (
          lib.mapAttrsToList (
            entryName: entryType:
            let
              relativePath = if prefix == "" then entryName else "${prefix}/${entryName}";
              fullPath = dir + "/${entryName}";
              lowerPath = lib.toLower relativePath;
              isBinary = lib.any (ext: lib.hasSuffix ext lowerPath) binarySkillExtensions;
              isExecutable =
                lib.hasPrefix "scripts/" relativePath
                || lib.hasSuffix ".sh" relativePath
                || lib.hasSuffix ".py" relativePath;
            in
            if
              prefix == ""
              && lib.elem entryName [
                "SKILL.md"
                "header.toml"
              ]
            then
              [ ]
            else if entryType == "directory" then
              walk relativePath fullPath
            else
              let
                content = if isBinary then null else builtins.readFile fullPath;
              in
              [
                {
                  inherit
                    relativePath
                    content
                    isBinary
                    isExecutable
                    ;
                  filename = entryName;
                  filepath = "${fullPath}";
                  bytes = if isBinary then 0 else builtins.stringLength content;
                  category =
                    if lib.hasPrefix "references/" relativePath then
                      "reference"
                    else if lib.hasPrefix "scripts/" relativePath then
                      "script"
                    else if lib.hasPrefix "assets/" relativePath then
                      "asset"
                    else
                      "other";
                  mimeType =
                    if lib.hasSuffix ".md" relativePath then
                      "text/markdown"
                    else if lib.hasSuffix ".json" relativePath then
                      "application/json"
                    else if isBinary then
                      "application/octet-stream"
                    else
                      "text/plain";
                }
              ]
          ) (builtins.readDir dir)
        );
    in
    walk "" skillDir;
  excludedLibrechatSkills = [
    "composer-reaper"
    "gh"
    "herdr"
    "slack"
    "zk"
  ];
  provisionedSkillNames = lib.sort (a: b: a < b) (
    lib.filter (name: !(lib.elem name excludedLibrechatSkills)) (
      builtins.attrNames assistantsCompose.skillDirs
    )
  );
  provisionedAgentNames = lib.sort (a: b: a < b) (builtins.attrNames assistantsCompose.agentDirs);
  provisionedCommandNames = lib.sort (a: b: a < b) (
    builtins.attrNames (lib.filterAttrs (_: entry: !entry.secret) assistantsCompose.commandRegistry)
  );
  sharedSkillNames = [
    "communication-rules"
    "deep-research"
    "delegate-task"
    "diagram-design"
    "frontend-design"
    "logo-design"
    "marp-presentations"
    "web-interface-guidelines"
    "writing-well"
  ];
  librechatAssistantsManifest = pkgs.writeText "librechat-assistants-manifest.json" (
    builtins.toJSON {
      excludedSkills = excludedLibrechatSkills;
      agents = map (
        name:
        let
          agentDir = assistantsRoot + "/agents/${name}";
          header = assistantsCompose.readHeader agentDir;
          claudeModel = header.routing.claude.model or "";
        in
        {
          id = "agent_${name}";
          inherit name mcpServerNames;
          description = header.common.description;
          instructions =
            lib.trim (builtins.readFile (agentDir + "/prompt.md")) + "\n\n" + assistantsCompose.houseStyleBody;
          provider = "anthropic";
          model = if claudeModel == "claude-opus-5-5" then "claude-opus-5-5" else "claude-sonnet-5-5";
          tools = [
            "execute_code"
            "memory"
          ]
          ++ mcpTools;
        }
      ) provisionedAgentNames;
      skills = map (
        skillName:
        let
          skillDir = assistantsRoot + "/skills/${skillName}";
          header = assistantsCompose.readHeader skillDir;
        in
        {
          name = skillName;
          displayTitle = skillName;
          shared = lib.elem skillName sharedSkillNames;
          description = header.common.description;
          body =
            if builtins.pathExists (skillDir + "/SKILL.md") then
              lib.trim (builtins.readFile (skillDir + "/SKILL.md"))
            else
              stripFrontmatter assistantsCompose.composeSkills.${skillName}.content;
          frontmatter = assistantsCompose.headerFor "skill" "claude" skillName skillDir;
          files = collectSkillFiles skillDir;
        }
      ) provisionedSkillNames;
      commands = map (
        cmdName:
        let
          entry = assistantsCompose.commandRegistry.${cmdName};
        in
        {
          command = cmdName;
          name = cmdName;
          oneliner = entry.header.common.description;
          prompt = lib.trim (builtins.readFile (entry.path + "/command.md"));
        }
      ) provisionedCommandNames;
    }
  );
  librechatProvisionUsers = pkgs.writeShellApplication {
    name = "librechat-provision-users";
    runtimeInputs = [ pkgs.mongosh ];
    # Single-quoted strings in the mongosh --eval block are intentional
    # JavaScript, not shell expressions; disable shellcheck accordingly.
    checkPhase = "";
    text = ''
      mongoUri="mongodb://127.0.0.1:27017/librechat"
      export MANIFEST_FILE="''${MANIFEST_FILE:-${librechatAssistantsManifest}}"

      : "''${HASH_MARTIN:?}"
      : "''${HASH_LOUISE:?}"
      : "''${HASH_AGATHA:?}"

      upsertUser() {
        local email="$1"
        local name="$2"
        local username="$3"
        local role="$4"
        local hashFile="$5"
        local passwordHash

        passwordHash="$(<"$hashFile")"

        EMAIL="$email" \
        NAME="$name" \
        USERNAME="$username" \
        ROLE="$role" \
        PASSWORD_HASH="$passwordHash" \
          mongosh --quiet "$mongoUri" --eval '
            const now = new Date();

            db.users.updateOne(
              { email: process.env.EMAIL },
              {
                $set: {
                  email: process.env.EMAIL,
                  name: process.env.NAME,
                  username: process.env.USERNAME,
                  password: process.env.PASSWORD_HASH,
                  provider: "local",
                  role: process.env.ROLE,
                  emailVerified: true,
                  avatar: null,
                  updatedAt: now,
                },
                $setOnInsert: {
                  createdAt: now,
                },
              },
              { upsert: true },
            );
          '
      }

      upsertUser "martin@wimpress.org" "Martin Wimpress" "martin" "ADMIN" "$HASH_MARTIN"
      upsertUser "louise@wimpress.org" "Louise Wimpress" "louise" "USER" "$HASH_LOUISE"
      upsertUser "agatha@wimpress.org" "Agatha Wimpress" "agatha" "USER" "$HASH_AGATHA"

      mongosh --quiet "$mongoUri" --eval '
        const now = new Date();
        db.configs.updateOne(
          {
            principalType: "role",
            principalId: "ADMIN",
          },
          {
            $set: {
              principalType: "role",
              principalId: "ADMIN",
              principalModel: "Role",
              priority: 10,
              isActive: true,
              tombstones: ["modelSpecs"],
              overrides: {
                interface: {
                  modelSelect: true,
                  parameters: true,
                  presets: true,
                },
                endpoints: {
                  custom: [
                    {
                      name: "OpenAI (Codex)",
                      apiKey: "cliproxyapi",
                      baseURL: "http://127.0.0.1:8317/v1",
                      models: {
                        default: [
                          "gpt-6.2-sol",
                          "gpt-6.2-astra",
                          "gpt-6.1-terra",
                          "gpt-6-luna",
                        ],
                        fetch: true,
                      },
                      tokenConfig: {
                        "gpt-6.2-sol": {
                          prompt: 0,
                          completion: 0,
                          context: 1050000,
                        },
                        "gpt-6.2-astra": {
                          prompt: 0,
                          completion: 0,
                          context: 1050000,
                        },
                        "gpt-6.1-terra": {
                          prompt: 0,
                          completion: 0,
                          context: 1050000,
                        },
                        "gpt-6-luna": {
                          prompt: 0,
                          completion: 0,
                          context: 1050000,
                        },
                      },
                    },
                  ],
                },
                mcpServers: {
                  "cloudflare-docs": {
                    type: "streamable-http",
                    url: "https://docs.mcp.cloudflare.com/mcp",
                    requiresOAuth: false,
                    chatMenu: true,
                    startup: true,
                  },
                  "cloudflare-api": {
                    type: "streamable-http",
                    url: "https://mcp.cloudflare.com/mcp",
                    headers: {
                      Authorization: "Bearer ''${CLOUDFLARE_API_TOKEN}",
                    },
                    requiresOAuth: false,
                    chatMenu: true,
                    startup: true,
                  },
                  context7: {
                    type: "streamable-http",
                    url: "https://mcp.context7.com/mcp",
                    headers: {
                      Authorization: "Bearer ''${CONTEXT7_API_KEY}",
                    },
                    requiresOAuth: false,
                    chatMenu: true,
                    startup: true,
                  },
                  linear: {
                    type: "streamable-http",
                    url: "https://mcp.linear.app/mcp",
                    headers: {
                      Authorization: "Bearer ''${LINEAR_API_KEY}",
                    },
                    requiresOAuth: false,
                    chatMenu: true,
                    startup: false,
                    initTimeout: 30000,
                    timeout: 60000,
                    serverInstructions: true,
                  },
                  nixos: {
                    type: "streamable-http",
                    url: "http://127.0.0.1:3081/mcp",
                    requiresOAuth: false,
                    chatMenu: true,
                    startup: true,
                  },
                },
              },
              updatedAt: now,
            },
            $setOnInsert: {
              createdAt: now,
            },
          },
          { upsert: true },
        );

        const manifest = JSON.parse(fs.readFileSync(process.env.MANIFEST_FILE, "utf8"));
        const martin = db.users.findOne({ email: "martin@wimpress.org" });
        if (!martin) {
          throw new Error("Expected user martin@wimpress.org was not found in db.users");
        }

        const ensureRole = (accessRoleId, resourceType, permBits, name, description) => {
          db.accessroles.updateOne(
            { accessRoleId },
            {
              $setOnInsert: {
                accessRoleId,
                name,
                description,
                resourceType,
                permBits,
                createdAt: now,
                updatedAt: now,
              },
            },
            { upsert: true },
          );
          return db.accessroles.findOne({ accessRoleId });
        };

        const agentOwnerRole = ensureRole(
          "agent_owner",
          "agent",
          15,
          "com_ui_role_owner",
          "com_ui_role_owner_desc",
        );
        const promptGroupOwnerRole = ensureRole(
          "promptGroup_owner",
          "promptGroup",
          15,
          "com_ui_role_owner",
          "com_ui_role_owner_desc",
        );
        const skillOwnerRole = ensureRole(
          "skill_owner",
          "skill",
          15,
          "com_ui_role_owner",
          "com_ui_role_owner_desc",
        );
        const skillViewerRole = ensureRole(
          "skill_viewer",
          "skill",
          1,
          "com_ui_role_viewer",
          "com_ui_role_viewer_desc",
        );

        const upsertOwnerAcl = (resourceType, resourceId, roleId) => {
          db.aclentries.updateOne(
            {
              principalType: "user",
              principalId: martin._id,
              resourceType,
              resourceId,
            },
            {
              $set: {
                principalType: "user",
                principalId: martin._id,
                principalModel: "User",
                resourceType,
                resourceId,
                permBits: 15,
                roleId,
                grantedBy: martin._id,
                grantedAt: now,
                updatedAt: now,
              },
              $setOnInsert: {
                createdAt: now,
              },
            },
            { upsert: true },
          );
        };

        const syncPublicViewerAcl = (resourceType, resourceId, roleId, isShared) => {
          if (isShared) {
            db.aclentries.updateOne(
              {
                principalType: "public",
                resourceType,
                resourceId,
              },
              {
                $set: {
                  principalType: "public",
                  resourceType,
                  resourceId,
                  permBits: 1,
                  roleId,
                  grantedBy: martin._id,
                  grantedAt: now,
                  updatedAt: now,
                },
                $setOnInsert: {
                  createdAt: now,
                },
              },
              { upsert: true },
            );
          } else {
            db.aclentries.deleteMany({
              principalType: "public",
              resourceType,
              resourceId,
            });
          }
        };

        const skillIds = [];
        for (const skill of manifest.skills) {
          db.skills.updateOne(
            { name: skill.name, author: martin._id },
            {
              $set: {
                name: skill.name,
                displayTitle: skill.displayTitle,
                description: skill.description,
                body: skill.body,
                frontmatter: skill.frontmatter,
                category: "",
                disableModelInvocation: false,
                userInvocable: true,
                defaultActiveOnShare: Boolean(skill.shared),
                author: martin._id,
                authorName: martin.name,
                source: "inline",
                fileCount: skill.files.length,
                alwaysApply: false,
                updatedAt: now,
              },
              $setOnInsert: {
                version: 1,
                createdAt: now,
              },
            },
            { upsert: true },
          );

          const skillDoc = db.skills.findOne({ name: skill.name, author: martin._id });
          skillIds.push(skillDoc._id.toString());

          const currentRelativePaths = [];
          for (const f of skill.files) {
            currentRelativePaths.push(f.relativePath);
            const fileId =
              "nix-" + skill.name + "-" + f.relativePath.replace(/[^a-zA-Z0-9._-]/g, "_");
            db.skillfiles.updateOne(
              { skillId: skillDoc._id, relativePath: f.relativePath },
              {
                $set: {
                  skillId: skillDoc._id,
                  relativePath: f.relativePath,
                  file_id: fileId,
                  filename: f.filename,
                  filepath: f.filepath,
                  source: "local",
                  mimeType: f.mimeType,
                  bytes: f.bytes,
                  category: f.category,
                  isExecutable: Boolean(f.isExecutable),
                  isBinary: Boolean(f.isBinary),
                  content: f.content,
                  author: martin._id,
                  updatedAt: now,
                },
                $setOnInsert: {
                  createdAt: now,
                },
              },
              { upsert: true },
            );
          }

          db.skillfiles.deleteMany({
            skillId: skillDoc._id,
            relativePath: { $nin: currentRelativePaths },
          });

          upsertOwnerAcl("skill", skillDoc._id, skillOwnerRole._id);
          syncPublicViewerAcl("skill", skillDoc._id, skillViewerRole._id, Boolean(skill.shared));
        }

        if (Array.isArray(manifest.excludedSkills) && manifest.excludedSkills.length > 0) {
          const staleSkills = db.skills
            .find({ name: { $in: manifest.excludedSkills }, author: martin._id })
            .toArray();
          if (staleSkills.length > 0) {
            const staleSkillIds = staleSkills.map((doc) => doc._id);
            db.skillfiles.deleteMany({ skillId: { $in: staleSkillIds } });
            db.aclentries.deleteMany({
              resourceType: "skill",
              resourceId: { $in: staleSkillIds },
            });
            db.skills.deleteMany({ _id: { $in: staleSkillIds } });
          }
        }

        const allAgentIds = manifest.agents.map((a) => a.id);

        for (const agent of manifest.agents) {
          const otherAgentIds = allAgentIds.filter((id) => id !== agent.id);
          const isCoordinator = agent.name === "penfold";
          const subagentsConfig = {
            enabled: isCoordinator,
            allowSelf: false,
            agent_ids: isCoordinator ? otherAgentIds : [],
          };
          const versionEntry = {
            name: agent.name,
            description: agent.description,
            instructions: agent.instructions,
            provider: agent.provider,
            model: agent.model,
            model_parameters: {},
            tools: agent.tools,
            mcpServerNames: agent.mcpServerNames,
            skills: skillIds,
            skills_enabled: true,
            skills_scope: "all",
            stateful_code_sessions: true,
            stateful_code_environment: "conversation",
            subagents: subagentsConfig,
            edges: [],
            createdAt: now,
            updatedAt: now,
          };

          db.agents.updateOne(
            { id: agent.id },
            {
              $set: {
                id: agent.id,
                name: agent.name,
                description: agent.description,
                instructions: agent.instructions,
                provider: agent.provider,
                model: agent.model,
                model_parameters: {},
                tools: agent.tools,
                mcpServerNames: agent.mcpServerNames,
                skills: skillIds,
                skills_enabled: true,
                skills_scope: "all",
                stateful_code_sessions: true,
                stateful_code_environment: "conversation",
                subagents: subagentsConfig,
                author: martin._id,
                authorName: martin.name,
                category: "general",
                is_promoted: false,
                edges: [],
                conversation_starters: [],
                tool_resources: {},
                versions: [versionEntry],
                updatedAt: now,
              },
              $setOnInsert: {
                createdAt: now,
              },
            },
            { upsert: true },
          );

          const agentDoc = db.agents.findOne({ id: agent.id });
          upsertOwnerAcl("agent", agentDoc._id, agentOwnerRole._id);
          db.aclentries.deleteMany({
            principalType: "public",
            resourceType: "agent",
            resourceId: agentDoc._id,
          });
        }

        db.conversations.updateMany(
          { maxContextTokens: { $lte: 1024 } },
          { $unset: { maxContextTokens: "" } },
        );
        db.presets.updateMany(
          { maxContextTokens: { $lte: 1024 } },
          { $unset: { maxContextTokens: "" } },
        );

        for (const cmd of manifest.commands) {
          db.promptgroups.updateOne(
            { command: cmd.command, author: martin._id },
            {
              $set: {
                name: cmd.name,
                command: cmd.command,
                oneliner: cmd.oneliner,
                category: "",
                author: martin._id,
                authorName: martin.name,
                updatedAt: now,
              },
              $setOnInsert: {
                numberOfGenerations: 0,
                createdAt: now,
              },
            },
            { upsert: true },
          );

          const groupDoc = db.promptgroups.findOne({ command: cmd.command, author: martin._id });

          db.prompts.updateOne(
            { groupId: groupDoc._id },
            {
              $set: {
                groupId: groupDoc._id,
                author: martin._id,
                prompt: cmd.prompt,
                type: "text",
                updatedAt: now,
              },
              $setOnInsert: {
                createdAt: now,
              },
            },
            { upsert: true },
          );

          const promptDoc = db.prompts.findOne({ groupId: groupDoc._id });
          db.promptgroups.updateOne(
            { _id: groupDoc._id },
            { $set: { productionId: promptDoc._id } },
          );

          upsertOwnerAcl("promptGroup", groupDoc._id, promptGroupOwnerRole._id);
        }
      '
    '';
  };
in
{
  imports = [
    "${inputs.nixpkgs-unstable}/nixos/modules/services/misc/cliproxyapi.nix"
  ];

  config = lib.mkIf (noughtyLib.hostHasTag "librechat") {
    fonts.packages = [
      pkgs.dejavu_fonts
      pkgs.geist-font
      pkgs.inter
      pkgs.nerd-fonts.fira-code
      pkgs.noto-fonts-color-emoji
      pkgs.work-sans
    ];

    environment.systemPackages = [
      config.services.cliproxyapi.package
    ];

    environment.shellAliases = {
      cliproxyapi-codex-device-login = "sudo -u cliproxyapi cliproxyapi -config /var/lib/cliproxyapi/config.yaml -codex-device-login";
      cliproxyapi-codex-login = "sudo -u cliproxyapi cliproxyapi -config /var/lib/cliproxyapi/config.yaml -codex-login -no-browser";
      cliproxyapi-log = "journalctl _SYSTEMD_UNIT=cliproxyapi.service";
      librechat-log = "journalctl _SYSTEMD_UNIT=librechat.service";
    };

    sops.secrets.ANTHROPIC_API_KEY = {
      sopsFile = ../../../../secrets/ai.yaml;
      path = "/run/secrets/ANTHROPIC_API_KEY";
      owner = "root";
      group = "root";
      mode = "0400";
    };

    sops.secrets.GEMINI_API_KEY = {
      sopsFile = ../../../../secrets/ai.yaml;
      path = "/run/secrets/GEMINI_API_KEY";
      owner = "root";
      group = "root";
      mode = "0400";
    };

    sops.secrets.CONTEXT7_API_KEY = {
      sopsFile = ../../../../secrets/mcp.yaml;
      path = "/run/secrets/CONTEXT7_API_KEY";
      owner = "root";
      group = "root";
      mode = "0400";
    };

    sops.secrets.LINEAR_API_KEY = {
      sopsFile = ../../../../secrets/linear.yaml;
      key = "wimpysworld";
      path = "/run/secrets/LINEAR_API_KEY";
      owner = "root";
      group = "root";
      mode = "0400";
    };

    sops.secrets.CLOUDFLARE_ACCOUNT_ID = lib.mkIf hasCloudflareSopsFile {
      sopsFile = cloudflareSopsFile;
      path = "/run/secrets/CLOUDFLARE_ACCOUNT_ID";
      owner = "root";
      group = "root";
      mode = "0400";
    };

    sops.secrets.CLOUDFLARE_API_TOKEN = lib.mkIf hasCloudflareSopsFile {
      sopsFile = cloudflareSopsFile;
      path = "/run/secrets/CLOUDFLARE_API_TOKEN";
      owner = "root";
      group = "root";
      mode = "0400";
    };

    sops.secrets.CREDS_KEY = {
      sopsFile = ../../../../secrets/librechat.yaml;
      path = "/run/secrets/CREDS_KEY";
      owner = "root";
      group = "root";
      mode = "0400";
    };

    sops.secrets.CREDS_IV = {
      sopsFile = ../../../../secrets/librechat.yaml;
      path = "/run/secrets/CREDS_IV";
      owner = "root";
      group = "root";
      mode = "0400";
    };

    sops.secrets.GH_TOKEN = {
      sopsFile = ../../../../secrets/librechat.yaml;
      path = "/run/secrets/GH_TOKEN";
      owner = "root";
      group = "root";
      mode = "0400";
    };

    sops.secrets.JWT_SECRET = {
      sopsFile = ../../../../secrets/librechat.yaml;
      path = "/run/secrets/JWT_SECRET";
      owner = "root";
      group = "root";
      mode = "0400";
    };

    sops.secrets.JWT_REFRESH_SECRET = {
      sopsFile = ../../../../secrets/librechat.yaml;
      path = "/run/secrets/JWT_REFRESH_SECRET";
      owner = "root";
      group = "root";
      mode = "0400";
    };

    sops.secrets.MEILI_MASTER_KEY = {
      sopsFile = ../../../../secrets/librechat.yaml;
      path = "/run/secrets/MEILI_MASTER_KEY";
      owner = "root";
      group = "root";
      mode = "0440";
    };

    sops.secrets.USER_PW_MARTIN = {
      sopsFile = ../../../../secrets/librechat.yaml;
      owner = "root";
      group = "root";
      mode = "0400";
    };

    sops.secrets.USER_PW_LOUISE = {
      sopsFile = ../../../../secrets/librechat.yaml;
      owner = "root";
      group = "root";
      mode = "0400";
    };

    sops.secrets.USER_PW_AGATHA = {
      sopsFile = ../../../../secrets/librechat.yaml;
      owner = "root";
      group = "root";
      mode = "0400";
    };

    # Create the LibreChat tunnel in Cloudflare first, then encrypt the
    # tunnel token from the dashboard install connector flow into
    # secrets/cloudflare.yaml as CLOUDFLARE_TUNNEL_TOKEN_LIBRECHAT before
    # enabling the tunnel here.
    sops.secrets.CLOUDFLARE_TUNNEL_TOKEN_LIBRECHAT = lib.mkIf hasCloudflareSopsFile {
      sopsFile = cloudflareSopsFile;
      path = "/run/secrets/CLOUDFLARE_TUNNEL_TOKEN_LIBRECHAT";
      owner = "root";
      group = "root";
      mode = "0400";
    };

    networking.firewall = {
      # Allow public internet egress from librechat-code-sandbox while blocking
      # new connections to localhost services (MongoDB, cliproxyapi, Meilisearch),
      # RFC 1918 private LAN ranges, Tailscale, and link-local addresses.
      extraCommands = ''
        iptables -w -D OUTPUT -m owner --uid-owner librechat-code-sandbox -j librechat-sandbox-out 2>/dev/null || true
        iptables -w -F librechat-sandbox-out 2>/dev/null || true
        iptables -w -X librechat-sandbox-out 2>/dev/null || true
        iptables -w -N librechat-sandbox-out
        iptables -w -A librechat-sandbox-out -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
        iptables -w -A librechat-sandbox-out -d 127.0.0.53/32 -p udp --dport 53 -j ACCEPT
        iptables -w -A librechat-sandbox-out -d 127.0.0.53/32 -p tcp --dport 53 -j ACCEPT
        iptables -w -A librechat-sandbox-out -d 127.0.0.0/8 -j REJECT --reject-with icmp-port-unreachable
        iptables -w -A librechat-sandbox-out -d 10.0.0.0/8 -j REJECT --reject-with icmp-port-unreachable
        iptables -w -A librechat-sandbox-out -d 172.16.0.0/12 -j REJECT --reject-with icmp-port-unreachable
        iptables -w -A librechat-sandbox-out -d 192.168.0.0/16 -j REJECT --reject-with icmp-port-unreachable
        iptables -w -A librechat-sandbox-out -d 100.64.0.0/10 -j REJECT --reject-with icmp-port-unreachable
        iptables -w -A librechat-sandbox-out -d 169.254.0.0/16 -j REJECT --reject-with icmp-port-unreachable
        iptables -w -A librechat-sandbox-out -j RETURN
        iptables -w -I OUTPUT 1 -m owner --uid-owner librechat-code-sandbox -j librechat-sandbox-out

        ip6tables -w -D OUTPUT -m owner --uid-owner librechat-code-sandbox -j librechat-sandbox-out 2>/dev/null || true
        ip6tables -w -F librechat-sandbox-out 2>/dev/null || true
        ip6tables -w -X librechat-sandbox-out 2>/dev/null || true
        ip6tables -w -N librechat-sandbox-out
        ip6tables -w -A librechat-sandbox-out -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
        ip6tables -w -A librechat-sandbox-out -d ::1/128 -p tcp -j REJECT --reject-with tcp-reset
        ip6tables -w -A librechat-sandbox-out -d ::1/128 -j REJECT --reject-with icmp6-port-unreachable
        ip6tables -w -A librechat-sandbox-out -d fc00::/7 -p tcp -j REJECT --reject-with tcp-reset
        ip6tables -w -A librechat-sandbox-out -d fc00::/7 -j REJECT --reject-with icmp6-port-unreachable
        ip6tables -w -A librechat-sandbox-out -d fe80::/10 -p tcp -j REJECT --reject-with tcp-reset
        ip6tables -w -A librechat-sandbox-out -d fe80::/10 -j REJECT --reject-with icmp6-port-unreachable
        ip6tables -w -A librechat-sandbox-out -j RETURN
        ip6tables -w -I OUTPUT 1 -m owner --uid-owner librechat-code-sandbox -j librechat-sandbox-out
      '';
      extraStopCommands = ''
        iptables -w -D OUTPUT -m owner --uid-owner librechat-code-sandbox -j librechat-sandbox-out 2>/dev/null || true
        iptables -w -F librechat-sandbox-out 2>/dev/null || true
        iptables -w -X librechat-sandbox-out 2>/dev/null || true
        ip6tables -w -D OUTPUT -m owner --uid-owner librechat-code-sandbox -j librechat-sandbox-out 2>/dev/null || true
        ip6tables -w -F librechat-sandbox-out 2>/dev/null || true
        ip6tables -w -X librechat-sandbox-out 2>/dev/null || true
      '';
    };

    users.users.librechat-code-sandbox = {
      isSystemUser = true;
      group = "librechat-code-sandbox";
      home = "/var/lib/librechat-code-sandbox";
    };
    users.groups.librechat-code-sandbox = { };

    # Migrate state cleanly from the previous DynamicUser private directory.
    system.activationScripts.migrateLibrechatCodeSandbox = {
      deps = [ "users" ];
      text = ''
        if [ -L /var/lib/librechat-code-sandbox ]; then
          rm -f /var/lib/librechat-code-sandbox
          if [ -d /var/lib/private/librechat-code-sandbox ]; then
            mv /var/lib/private/librechat-code-sandbox /var/lib/librechat-code-sandbox
          fi
        fi
        if [ -d /var/lib/librechat-code-sandbox ]; then
          chown -R librechat-code-sandbox:librechat-code-sandbox /var/lib/librechat-code-sandbox
        fi
      '';
    };

    # Dump the MongoDB database, and back up the uploads and generated images in
    # the data directory in place. Meilisearch rebuilds its index from MongoDB.
    noughty.backups.sqlite.databases.librechat = {
      extraStageScript = lib.optionalString (noughtyLib.hostHasTag "mongodb") ''
        if ! ${lib.getExe' pkgs.mongodb-tools "mongodump"} --quiet \
          --uri="mongodb://127.0.0.1:27017/librechat" \
          --archive="$STAGE_DIR/librechat.archive"; then
          echo "WARNING: mongodump failed; continuing without the LibreChat database" >&2
          rm -f "$STAGE_DIR/librechat.archive"
        fi
      '';
      paths = [ config.services.librechat.dataDir ];
    };

    services.librechat = {
      enable = true;
      package = lib.mkDefault pkgs.librechat;
      meilisearch.enable = lib.mkDefault true;
      env = {
        ALLOW_EMAIL_LOGIN = lib.mkDefault true;
        ALLOWED_EMAIL_DOMAINS = lib.mkDefault "wimpress.org";
        ALLOW_REGISTRATION = lib.mkDefault false;
        ALLOW_SOCIAL_LOGIN = lib.mkDefault false;
        ALLOW_UNVERIFIED_EMAIL_LOGIN = lib.mkDefault true;
        # Required by LibreChat 0.8.8 alongside LIBRECHAT_CODE_BASEURL_STATEFUL so
        # stateful_code_sessions agents do not trip optsOutOfAttachedCodeEnvironment.
        CODE_ENVIRONMENT_DECISION_VERSION = lib.mkDefault "1";
        CODEAPI_AUTH_PROVIDER = lib.mkDefault "librechat-jwt";
        GOOGLE_MODELS = lib.mkDefault "gemini-4-neon,gemini-4-carbon,gemini-4-hydrogen,gemini-3.8-flash";
        HOST = lib.mkDefault "127.0.0.1";
        LIBRECHAT_CODE_BASEURL = lib.mkDefault "http://127.0.0.1:3082";
        LIBRECHAT_CODE_BASEURL_STATEFUL = lib.mkDefault "http://127.0.0.1:3082";
        MONGO_URI = lib.mkIf (noughtyLib.hostHasTag "mongodb") (
          lib.mkDefault "mongodb://localhost:27017/librechat"
        );
        NODE_OPTIONS = lib.mkDefault "--require ${./preload-tokens.cjs}";
      };
      credentials = {
        ANTHROPIC_API_KEY = config.sops.secrets.ANTHROPIC_API_KEY.path;
        CLOUDFLARE_API_TOKEN = lib.mkIf hasCloudflareSopsFile config.sops.secrets.CLOUDFLARE_API_TOKEN.path;
        CODEAPI_JWT_PRIVATE_KEY_BASE64 = "/var/lib/librechat-codeapi-keys/private.pem.b64";
        CONTEXT7_API_KEY = config.sops.secrets.CONTEXT7_API_KEY.path;
        CREDS_IV = config.sops.secrets.CREDS_IV.path;
        CREDS_KEY = config.sops.secrets.CREDS_KEY.path;
        GEMINI_API_KEY = config.sops.secrets.GEMINI_API_KEY.path;
        GOOGLE_KEY = config.sops.secrets.GEMINI_API_KEY.path;
        JWT_REFRESH_SECRET = config.sops.secrets.JWT_REFRESH_SECRET.path;
        JWT_SECRET = config.sops.secrets.JWT_SECRET.path;
        LINEAR_API_KEY = config.sops.secrets.LINEAR_API_KEY.path;
      };
      settings = lib.mkDefault {
        version = "1.3.6";
        interface = {
          agentSelectorLimit = 20;
          skills = {
            defaultActiveOnShare = true;
          };
        };
        modelSpecs = {
          enforce = true;
          prioritize = true;
          list = [
            {
              name = "opus-5-5-medium";
              label = "Opus 5.5 (medium)";
              default = true;
              executeCode = true;
              memory = true;
              mcpServers = sharedMcpServerNames;
              skills = sharedSkillNames;
              preset = {
                endpoint = "anthropic";
                model = "claude-opus-5-5";
                thinking = true;
                effort = "medium";
              };
            }
            {
              name = "gemini-4-neon-high";
              label = "Gemini 4 Neon (high)";
              executeCode = true;
              memory = true;
              mcpServers = sharedMcpServerNames;
              skills = sharedSkillNames;
              preset = {
                endpoint = "google";
                model = "gemini-4-neon";
                thinking = true;
                thinkingLevel = "high";
              };
            }
            {
              name = "inkling-2-mini";
              label = "Inkling 2 Mini";
              executeCode = true;
              memory = true;
              mcpServers = sharedMcpServerNames;
              preset = {
                endpoint = "LlamaSwap (skrye)";
                model = "inkling-2-mini";
              };
            }
            {
              name = "qwen3-8-27b";
              label = "Qwen 3.8 27B";
              executeCode = true;
              memory = true;
              mcpServers = sharedMcpServerNames;
              preset = {
                endpoint = "LlamaSwap (zannah)";
                model = "qwen3.8-27b";
              };
            }
          ];
        };
        memory = {
          disabled = false;
          personalize = true;
          charLimit = 10000;
          messageWindowSize = 5;
          agent = {
            provider = "LlamaSwap (revan)";
            model = "qwen3.5-9b";
          };
        };
        summarization = {
          enabled = true;
          provider = "google";
          model = "gemini-4-hydrogen";
          parameters.thinkingLevel = "medium";
        };
        endpoints = {
          allowedAddresses = [
            "127.0.0.1:8317"
          ]
          ++ map (target: target.allowedAddress) llamaSwapTargets;
          all = {
            titleConvo = true;
            titleEndpoint = "LlamaSwap (revan)";
            titleModel = "qwen3.5-9b";
            activityLabel = true;
            activityEndpoint = "LlamaSwap (revan)";
            activityModel = "qwen3.5-9b";
            activityPhaseLabel = true;
            reasoningLabel = true;
          };
          agents = {
            maxSubagents = 12;
            capabilities = [
              "deferred_tools"
              "execute_code"
              "stateful_code_sessions"
              "file_search"
              "web_search"
              "artifacts"
              "subagents"
              "actions"
              "context"
              "skills"
              "memory"
              "ask_user_question"
              "tools"
              "chain"
              "ocr"
            ];
          };
          anthropic = {
            models = [
              "claude-sonnet-5-5"
              "claude-opus-5-5"
            ];
          };
          custom = map mkLlamaSwapEndpoint llamaSwapTargets;
        };
        mcpSettings = {
          allowedAddresses = [
            "127.0.0.1:3081"
            "127.0.0.1:3082"
          ];
        };
        mcpServers = {
          exa = {
            type = "streamable-http";
            url = "https://mcp.exa.ai/mcp?tools=web_search_exa,web_fetch_exa,web_search_advanced_exa";
            requiresOAuth = false;
            chatMenu = true;
            startup = true;
          };
        };
      };
    };

    services.meilisearch.masterKeyFile = lib.mkDefault config.sops.secrets.MEILI_MASTER_KEY.path;

    services.cliproxyapi = {
      enable = true;
      package = lib.mkDefault pkgs.cliproxyapi;
      settings = {
        server = {
          host = "127.0.0.1";
          port = 8317;
        };
        oauth = {
          auth-dir = "/var/lib/cliproxyapi";
        };
      };
    };

    systemd.services.librechat-mcp-nixos = {
      description = "Local NixOS MCP server for LibreChat";
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];
      path = [ pkgs.nix ];
      environment = {
        FASTMCP_CHECK_FOR_UPDATES = "off";
        HOME = "/tmp";
        MCP_NIXOS_HOST = "127.0.0.1";
        MCP_NIXOS_PATH = "/mcp";
        MCP_NIXOS_PORT = "3081";
        MCP_NIXOS_TRANSPORT = "http";
      };
      serviceConfig = {
        Type = "simple";
        ExecStart = lib.getExe pkgs.mcp-nixos;
        Restart = lib.mkDefault "always";
        RestartSec = lib.mkDefault 5;
        DynamicUser = true;
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        ProtectControlGroups = true;
        ProtectKernelLogs = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_UNIX"
        ];
      };
    };

    systemd.services.librechat-codeapi-keygen = {
      description = "Generate Ed25519 JWT signing keys for LibreChat Code Interpreter";
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        User = "root";
        Group = "root";
        StateDirectory = "librechat-codeapi-keys";
        StateDirectoryMode = "0755";
        ExecStart = lib.getExe librechatCodeApiKeygen;
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ProtectHome = true;
      };
    };

    systemd.services.librechat-code-sandbox = {
      description = "Local Code Interpreter sandbox service for LibreChat";
      after = [
        "network.target"
        "librechat-codeapi-keygen.service"
      ];
      requires = [ "librechat-codeapi-keygen.service" ];
      wantedBy = [ "multi-user.target" ];
      path = sandboxPathPackages;
      environment = {
        BWRAP_BIN = "${lib.getExe pkgs.bubblewrap}";
        CODEAPI_JWT_AUDIENCE = "codeapi";
        CODEAPI_JWT_ISSUER = "librechat";
        CODEAPI_JWT_PUBLIC_KEY_FILE = "/var/lib/librechat-codeapi-keys/public.pem";
        HOST = "127.0.0.1";
        PASTA_BIN = "${lib.getExe' pkgs.passt "pasta"}";
        PORT = "3082";
        REQUESTS_CA_BUNDLE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
        SANDBOX_ADMIN_GIT_CONFIG = "${sandboxAdminGitConfig}";
        SANDBOX_CACHE_TTL_DAYS = "14";
        SANDBOX_CHROME_BIN = "${lib.getExe pkgs.chromium}";
        SANDBOX_CLEANUP_INTERVAL_SEC = "21600";
        SANDBOX_ETC_DIR = "${sandboxEtc}";
        SANDBOX_STORAGE_TTL_DAYS = "30";
        SANDBOX_STORE_PATHS_FILE = "${sandboxClosure}/store-paths";
        SANDBOX_WORKSPACE_TTL_DAYS = "7";
        SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
        STATE_DIR = "/var/lib/librechat-code-sandbox";
      };
      serviceConfig = {
        Type = "simple";
        ExecStart = "${lib.getExe serverPython} ${librechatCodeSandbox}/libexec/code-sandbox.py";
        Restart = lib.mkDefault "always";
        RestartSec = lib.mkDefault 5;
        User = "librechat-code-sandbox";
        Group = "librechat-code-sandbox";
        LoadCredential = [
          "GH_TOKEN:${config.sops.secrets.GH_TOKEN.path}"
        ]
        ++ lib.optionals hasCloudflareSopsFile [
          "CLOUDFLARE_ACCOUNT_ID:${config.sops.secrets.CLOUDFLARE_ACCOUNT_ID.path}"
          "CLOUDFLARE_API_TOKEN:${config.sops.secrets.CLOUDFLARE_API_TOKEN.path}"
        ];
        StateDirectory = "librechat-code-sandbox";
        StateDirectoryMode = "0700";
        TemporaryFileSystem = "/mnt:mode=0755";
        MemoryHigh = "6G";
        MemoryMax = "8G";
        CPUQuota = "400%";
        TasksMax = 512;
        LimitNOFILE = "65536:524288";
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        ProtectControlGroups = true;
        # Leave /proc unmasked so bwrap --proc /proc can mount a private PID
        # namespace without failing Linux's mount_too_revealing check. The
        # service runs unprivileged with NoNewPrivileges, so /proc/sys and
        # /proc/kmsg stay protected by kernel permissions.
        ProtectKernelLogs = false;
        ProtectKernelModules = true;
        ProtectKernelTunables = false;
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_NETLINK"
          "AF_UNIX"
        ];
      };
    };

    systemd.services.librechat = {
      after = [
        "cliproxyapi.service"
        "librechat-code-sandbox.service"
        "librechat-codeapi-keygen.service"
        "librechat-mcp-nixos.service"
      ]
      ++ lib.optional (noughtyLib.hostHasTag "inference") "llama-swap.service"
      ++ lib.optionals (noughtyLib.hostHasTag "mongodb") [
        "mongodb.service"
        "librechat-provision-users.service"
      ];
      requires = [ "librechat-codeapi-keygen.service" ];
      wants = [
        "cliproxyapi.service"
        "librechat-code-sandbox.service"
        "librechat-mcp-nixos.service"
      ]
      ++ lib.optional (noughtyLib.hostHasTag "inference") "llama-swap.service"
      ++ lib.optionals (noughtyLib.hostHasTag "mongodb") [
        "mongodb.service"
        "librechat-provision-users.service"
      ];
    };

    systemd.services.librechat-provision-users = lib.mkIf (noughtyLib.hostHasTag "mongodb") {
      description = "Provision initial LibreChat user accounts.";
      wantedBy = [ "multi-user.target" ];
      after = [ "mongodb.service" ];
      wants = [ "mongodb.service" ];
      environment = {
        HASH_MARTIN = config.sops.secrets.USER_PW_MARTIN.path;
        HASH_LOUISE = config.sops.secrets.USER_PW_LOUISE.path;
        HASH_AGATHA = config.sops.secrets.USER_PW_AGATHA.path;
        MANIFEST_FILE = "${librechatAssistantsManifest}";
      };
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        User = "root";
        ExecStart = lib.getExe librechatProvisionUsers;
      };
    };

    systemd.services.cloudflared-librechat = lib.mkIf hasCloudflareSopsFile {
      description = "Cloudflare Tunnel connector for LibreChat";
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];
      serviceConfig = {
        Type = "simple";
        ExecStart = lib.concatStringsSep " " [
          (lib.getExe pkgs.cloudflared)
          "tunnel"
          "--no-autoupdate"
          "run"
          "--token-file"
          config.sops.secrets.CLOUDFLARE_TUNNEL_TOKEN_LIBRECHAT.path
        ];
        Restart = lib.mkDefault "always";
        RestartSec = lib.mkDefault 5;
        User = lib.mkDefault "root";
        Group = lib.mkDefault "root";

        # Restrict the connector to outbound access and secret reads.
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        ProtectControlGroups = true;
        ProtectKernelLogs = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_UNIX"
        ];
      };
    };

    # Remotely-managed tunnels store published application routing in
    # Cloudflare. Configure ai.wimpys.world -> http://127.0.0.1:3080 in the
    # Cloudflare dashboard or API for this tunnel.
  };
}
