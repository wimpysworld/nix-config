# Run by checks.x86_64-linux.moltis-tools.
{
  lib,
  pkgs,
  homeConfigurations,
}:
let
  hosts = [
    "skrye"
    "zannah"
    "traya"
  ];
  # Expose the nested script without building or running either launcher.
  launcherScripts =
    host:
    let
      home = homeConfigurations."martin@${host}";
      module = import ../../home-manager/_mixins/agentic/moltis {
        inherit (home) config pkgs;
        inherit (home._module.specialArgs) inputs;
        inherit (home._module.args) noughtyLib;
        lib = lib // {
          hm = home.config.lib;
          getExe =
            package:
            if (package.name or "") == "moltis-in-fence" then
              "MOLTIS_TEST_INNER_START${package.text}MOLTIS_TEST_INNER_END"
            else
              lib.getExe package;
        };
      };
      outer = lib.findFirst (
        package: package.name == "moltis-fenced"
      ) (throw "Missing Moltis launcher") module.config.content.home.packages;
      parts = lib.splitString "MOLTIS_TEST_INNER_START" outer.text;
    in
    {
      outer = builtins.head parts;
      inner = builtins.head (lib.splitString "MOLTIS_TEST_INNER_END" (builtins.elemAt parts 1));
    };
  launcherFixtures = map (
    host:
    let
      c = (homeConfigurations."martin@${host}").config;
    in
    {
      inherit host;
      inherit (launcherScripts host) inner outer;
      paths = lib.mapAttrs (_: secret: secret.path) c.sops.secrets // {
        template = c.sops.templates."moltis.toml".path;
        sshKey = "${c.home.homeDirectory}/.ssh/id_rsa";
      };
    }
  ) hosts;
  mcporter =
    lib.findFirst (package: (package.pname or "") == "mcporter")
      (throw "Moltis requires the pinned MCPorter package")
      homeConfigurations."martin@skrye".config.home.packages;
  cloudflareWrapper = pkgs.callPackage ../../home-manager/_mixins/agentic/mcp/cloudflare-api {
    apiTokenPath = "/synthetic/cloudflare-token";
  };
  checkRestartInputs =
    host:
    let
      home = homeConfigurations."martin@${host}";
      c = home.config;
      restartState =
        config:
        if c.noughty.host.is.darwin then
          config.home.activation.restartMoltis.data
        else
          config.systemd.user.services.moltis.Unit.X-Restart-Triggers;
      withChanges = changes: restartState (home.extendModules { modules = [ changes ]; }).config;
      original = restartState c;
    in
    assert withChanges { } == original;
    assert
      withChanges {
        sops.secrets.GH_TOKEN.key = lib.mkForce "moltis-restart-test";
      } != original;
    assert
      withChanges {
        sops.secrets.GH_TOKEN.sopsFile = lib.mkForce (
          builtins.toFile "moltis-restart-test.yaml" "synthetic encrypted source change\n"
        );
      } != original;
    assert
      withChanges {
        sops.secrets.MOLTIS_LINEAR_CLIENT_SECRET.key = lib.mkForce "moltis/restart-test/client_secret";
      } != original;
    assert
      withChanges {
        noughty.host.gpu.compute.acceleration = lib.mkForce (
          if (c.noughty.host.gpu.compute.acceleration or null) == "vulkan" then "cuda" else "vulkan"
        );
      } != original;
    true;
  checkHost =
    host:
    let
      home = homeConfigurations."martin@${host}";
      c = home.config;
      disabled =
        (home.extendModules {
          modules = [ { noughty.host.tags = lib.mkForce (lib.remove "moltis" c.noughty.host.tags); } ];
        }).config;
      scripts = launcherScripts host;
      context = c.agentic.moltis.toolsContext;
      tools = builtins.filter (
        entry:
        lib.hasSuffix "/TOOLS.md" entry.path && lib.hasPrefix "${c.home.homeDirectory}/.moltis/" entry.path
      ) c.agentic.assistants.ownedSpec.files;
      body = builtins.readFile (builtins.head tools).source;
      darwin = context.platform == "darwin";
      settings = c.agentic.moltis.settings;
      cli = builtins.fromJSON (
        builtins.unsafeDiscardStringContext c.xdg.configFile."moltis/mcporter.json".text
      );
      envNames = map (entry: entry.name) c.agentic.moltis.envPlumbing;
    in
    assert builtins.all (
      entry: !(lib.hasPrefix "${c.home.homeDirectory}/.moltis/" entry.path)
    ) disabled.agentic.assistants.ownedSpec.files;
    assert !(lib.any (package: (package.name or "") == "moltis-fenced") disabled.home.packages);
    assert !(lib.hasInfix "CLOUDFLARE_API_TOKEN" scripts.inner);
    assert !(lib.hasInfix "export CLOUDFLARE_API_TOKEN" scripts.outer);
    assert !(lib.hasInfix "export LINEAR_API_KEY" scripts.inner);
    assert lib.hasInfix "unset LINEAR_API_KEY" scripts.inner;
    assert !(disabled.sops.secrets ? MOLTIS_LINEAR_CLIENT_ID);
    assert !(disabled.sops.secrets ? MOLTIS_LINEAR_CLIENT_SECRET);
    assert !(lib.hasInfix "@ENVIRONMENT@" body);
    assert !(lib.hasInfix "<SOPS:" body);
    assert cli.mcpServers.linear.lifecycle == "ephemeral";
    assert lib.hasSuffix "/bin/moltis-linear-server" cli.mcpServers.linear.command;
    assert !(cli.mcpServers.linear ? headers);
    assert !(cli.mcpServers.linear ? url);
    assert !(lib.hasInfix "<SOPS:" c.xdg.configFile."moltis/mcporter.json".text);
    assert !(lib.elem "LINEAR_API_KEY" envNames);
    assert !(settings.env ? LINEAR_API_KEY);
    assert !(settings.env ? MOLTIS_LINEAR_CLIENT_SECRET);
    assert settings.mcp.servers == { };
    assert settings.tools.policy.deny == [ "mcp_*" ];
    assert builtins.all (preset: preset.tools.deny == context.nativeMcpManagementTools) (
      builtins.attrValues settings.agents.presets
    );
    assert !c.noughty.host.is.linux || lib.elem "reloadSystemd" c.home.activation.refreshSopsNix.before;
    assert
      !c.noughty.host.is.linux || lib.elem "reloadSystemd" c.home.activation.assistantOwnedFiles.before;
    assert
      !darwin
      || builtins.all (step: lib.elem step c.home.activation.restartMoltis.after) [
        "refreshSopsNix"
        "assistantOwnedFiles"
        "setupLaunchAgents"
      ];
    true;
in
assert builtins.all checkRestartInputs hosts;
assert builtins.all checkHost hosts;
pkgs.runCommand "moltis-tools" { } ''
  ${pkgs.python3}/bin/python3 - ${builtins.toFile "moltis-launcher-fixtures.json" (builtins.unsafeDiscardStringContext (builtins.toJSON launcherFixtures))} ${pkgs.bash}/bin/bash ${pkgs.sqlite}/bin <<'PY'
  import json
  import os
  from pathlib import Path
  import re
  import sqlite3
  import subprocess
  import sys
  import tempfile

  fixtures = json.loads(Path(sys.argv[1]).read_text())
  bash = sys.argv[2]
  sqlite_bin = sys.argv[3]
  for fixture in fixtures:
      with tempfile.TemporaryDirectory() as directory:
          root = Path(directory)
          paths = {name: root / name for name in fixture["paths"]}
          for name, path in paths.items():
              path.write_text("synthetic-" + name)
          inner, outer = fixture["inner"], fixture["outer"]
          for name, original in fixture["paths"].items():
              inner = inner.replace(original, str(paths[name]))
              outer = outer.replace(original, str(paths[name]))
          prologue = inner.split("export MCPORTER_CONFIG=", 1)[1].split("export MOLTIS_DATA_DIR=", 1)[0]
          prologue = "set -euo pipefail\nexport MCPORTER_CONFIG=" + prologue
          child = """
  import os
  from pathlib import Path
  Path(os.environ["HOME"], "child-started").touch()
  assert "LINEAR_API_KEY" not in os.environ
  assert os.environ["CONTEXT7_API_KEY"] == "synthetic-CONTEXT7_API_KEY"
  assert "CLOUDFLARE_API_TOKEN" not in os.environ
  """
          command = prologue + f"{sys.executable} - <<'CHILD'\n{child}\nCHILD\n"
          env = {"HOME": directory, "PATH": os.defpath, "LINEAR_API_KEY": "synthetic-personal"}
          result = subprocess.run([bash, "-c", command], env=env, capture_output=True, timeout=5)
          assert result.returncode == 0, (fixture["host"], result.stderr)
          marker = root / "child-started"
          marker.unlink()
          ready = re.search(r"(\[\[ -r .*?\]\]) && break", outer).group(1)
          failed = re.search(r"if (\[\[ ! -r .*?\]\]); then", outer).group(1)
          for missing in (None, "MOLTIS_LINEAR_CLIENT_ID", "MOLTIS_LINEAR_CLIENT_SECRET", "CONTEXT7_API_KEY", "CLOUDFLARE_API_TOKEN", "MATRIX_PASSWORD"):
              if missing:
                  paths[missing].unlink()
              for condition, expected in ((ready, missing is None), (failed, missing is not None)):
                  result = subprocess.run([bash, "-c", condition], env=env, capture_output=True, timeout=5)
                  assert (result.returncode == 0) == expected, (fixture["host"], missing, condition)
              if missing == "CONTEXT7_API_KEY":
                  result = subprocess.run([bash, "-c", command], env=env, capture_output=True, timeout=5)
                  assert result.returncode != 0, (fixture["host"], missing)
                  assert not marker.exists(), (fixture["host"], missing, "child started without credentials")
              if missing:
                  paths[missing].write_text("synthetic-" + missing)
          readiness_tail = inner.split('mkdir -p "$HOME/.moltis"\n', 1)[1].split('if [[ -f "$MOLTIS_DATA_DIR/memory.db" ]]; then', 1)[0]
          timeout_cmd = "set -euo pipefail\n" + readiness_tail + f"{sys.executable} -c 'from pathlib import Path; import os; Path(os.environ[\"HOME\"], \"reached-cleanup\").touch()'\n"
          timeout_env = dict(env, MOLTIS_EMBEDDING_READY_TIMEOUT_SECS="0")
          result = subprocess.run([bash, "-c", timeout_cmd], env=timeout_env, capture_output=True, text=True, timeout=5)
          assert result.returncode != 0, (fixture["host"], "expected readiness timeout to fail")
          assert "moltis-in-fence: timed out waiting for the embedding model" in result.stderr, (fixture["host"], result.stderr)
          assert not (root / "reached-cleanup").exists(), (fixture["host"], "launcher continued after readiness timeout")
          data_dir = root / ".moltis"
          data_dir.mkdir(exist_ok=True)
          db_path = data_dir / "memory.db"
          with sqlite3.connect(db_path) as conn:
              conn.executescript("""
                  CREATE TABLE files (
                      path TEXT NOT NULL PRIMARY KEY,
                      source TEXT NOT NULL,
                      hash TEXT NOT NULL,
                      mtime INTEGER NOT NULL,
                      size INTEGER NOT NULL
                  );
                  CREATE TABLE chunks (
                      id TEXT NOT NULL PRIMARY KEY,
                      path TEXT NOT NULL,
                      source TEXT NOT NULL,
                      start_line INTEGER NOT NULL,
                      end_line INTEGER NOT NULL,
                      hash TEXT NOT NULL,
                      model TEXT NOT NULL,
                      text TEXT NOT NULL,
                      embedding BLOB,
                      updated_at TEXT NOT NULL DEFAULT (datetime('now'))
                  );
                  CREATE TABLE embedding_cache (
                      provider TEXT NOT NULL,
                      model TEXT NOT NULL,
                      provider_key TEXT NOT NULL,
                      hash TEXT NOT NULL,
                      embedding BLOB NOT NULL,
                      dims INTEGER NOT NULL,
                      updated_at TEXT NOT NULL DEFAULT (datetime('now')),
                      PRIMARY KEY (provider, model, provider_key, hash)
                  );
                  CREATE VIRTUAL TABLE chunks_fts USING fts5(
                      text,
                      content=chunks,
                      content_rowid=rowid
                  );
                  CREATE TRIGGER chunks_ai AFTER INSERT ON chunks BEGIN
                      INSERT INTO chunks_fts(rowid, text) VALUES (new.rowid, new.text);
                  END;
                  INSERT INTO files VALUES
                      ('stale.md', 'memory', 'h1', 1, 10),
                      ('null.md', 'memory', 'h2', 1, 10),
                      ('orphan.md', 'memory', 'h3', 1, 10),
                      ('empty.md', 'memory', 'h4', 1, 0),
                      ('valid.md', 'memory', 'h5', 1, 10);
                  INSERT INTO chunks (id, path, source, start_line, end_line, hash, model, text, embedding) VALUES
                      ('c-stale', 'stale.md', 'memory', 1, 1, 'h1', 'stale-model', 'stale text', X'01'),
                      ('c-null', 'null.md', 'memory', 1, 1, 'h2', 'qwen3-embedding-0.6b', 'null text', NULL),
                      ('c-valid', 'valid.md', 'memory', 1, 1, 'h5', 'qwen3-embedding-0.6b', 'valid text', X'02');
                  INSERT INTO chunks_fts(rowid, text) VALUES (999, 'orphanfts');
                  INSERT INTO embedding_cache (provider, model, provider_key, hash, embedding, dims) VALUES
                      ('custom', 'stale-model', 'k', 'h1', X'01', 1),
                      ('custom', 'qwen3-embedding-0.6b', 'k', 'h5', X'02', 1);
              """)
          cleanup_block = 'if [[ -f "$MOLTIS_DATA_DIR/memory.db" ]]; then' + inner.split('if [[ -f "$MOLTIS_DATA_DIR/memory.db" ]]; then', 1)[1].split("printf '[\"dcg-guard\"]\\n'", 1)[0]
          cleanup_env = dict(env, MOLTIS_DATA_DIR=str(data_dir), PATH=f"{sqlite_bin}:{os.defpath}")
          result = subprocess.run([bash, "-c", "set -euo pipefail\n" + cleanup_block], env=cleanup_env, capture_output=True, text=True, timeout=5)
          assert result.returncode == 0, (fixture["host"], result.stderr)
          with sqlite3.connect(db_path) as conn:
              assert [r[0] for r in conn.execute("SELECT path FROM files ORDER BY path")] == ["empty.md", "valid.md"], fixture["host"]
              assert [r[0] for r in conn.execute("SELECT id FROM chunks ORDER BY id")] == ["c-valid"], fixture["host"]
              assert [r[0] for r in conn.execute("SELECT text FROM chunks_fts WHERE chunks_fts MATCH 'orphanfts'")] == [], fixture["host"]
              assert [r[0] for r in conn.execute("SELECT text FROM chunks_fts WHERE chunks_fts MATCH 'valid'")] == ["valid text"], fixture["host"]
              assert [r[0] for r in conn.execute("SELECT model FROM embedding_cache")] == ["qwen3-embedding-0.6b"], fixture["host"]
  print("Moltis launcher checks passed for all three hosts.")
  PY
  ${pkgs.python3}/bin/python3 ${../../home-manager/_mixins/agentic/assistants/owned-files}/test_deploy.py
  PYTHONDONTWRITEBYTECODE=1 ${pkgs.python3}/bin/python3 ${../../home-manager/_mixins/agentic/moltis/mcp-cli-migration}/test_mcporter.py ${lib.getExe mcporter}
  PYTHONDONTWRITEBYTECODE=1 ${pkgs.python3}/bin/python3 ${../../home-manager/_mixins/agentic/moltis/linear-token}/test_linear_token.py
  PYTHONDONTWRITEBYTECODE=1 ${pkgs.python3}/bin/python3 ${../../home-manager/_mixins/agentic/moltis}/matrix-companion/test_companion.py
  PATH=${
    lib.makeBinPath [
      pkgs.coreutils
      pkgs.gnugrep
      pkgs.jq
    ]
  }:$PATH ${pkgs.python3}/bin/python3 - ${pkgs.bash}/bin/bash ${../../home-manager/_mixins/development/github/gh-review-unresolve.sh} ${../../home-manager/_mixins/development/github/gh-review-resolve.sh} ${../../home-manager/_mixins/development/github/gh-review-withdraw-approval.sh} <<'PY'
  import json
  import os
  from pathlib import Path
  import subprocess
  import sys
  import tempfile

  bash_bin, unresolve_script, resolve_script, withdraw_script = sys.argv[1:5]
  url = "https://github.com/owner/repo/pull/42#discussion_r987654"

  def write_stub(root: Path) -> Path:
      stub = root / "gh"
      stub.write_text(
          f"#!{bash_bin}\n"
          "set -euo pipefail\n"
          "call=$(($(wc -l <\"$GH_STUB_DIR/calls\") + 1))\n"
          "printf 'call\\n' >>\"$GH_STUB_DIR/calls\"\n"
          ": >\"$GH_STUB_DIR/argv-$call\"\n"
          "for arg in \"$@\"; do printf '%s\\n' \"$arg\" >>\"$GH_STUB_DIR/argv-$call\"; done\n"
          "cat \"$GH_STUB_DIR/response-$call\"\n"
      )
      stub.chmod(0o700)
      (root / "calls").write_text("")
      return stub

  def check_pagination(script: str, initial_resolved: bool, mutation_field: str, expected_msg: str) -> None:
      with tempfile.TemporaryDirectory() as directory:
          root = Path(directory)
          stub = write_stub(root)
          # Page 1 of reviewThreads: hasNextPage=true and a thread whose comments also have hasNextPage=true.
          (root / "response-1").write_text(json.dumps({
              "data": {
                  "repository": {
                      "pullRequest": {
                          "reviewThreads": {
                              "pageInfo": {"hasNextPage": True, "endCursor": "T1"},
                              "nodes": [{
                                  "id": "PRRT_page1",
                                  "isResolved": initial_resolved,
                                  "comments": {
                                      "pageInfo": {"hasNextPage": True, "endCursor": "C1"},
                                      "nodes": [{"databaseId": 111}],
                                  },
                              }],
                          },
                      },
                  },
              },
          }))
          # Page 2 of PRRT_page1 comments: no match, hasNextPage=false.
          (root / "response-2").write_text(json.dumps({
              "data": {
                  "node": {
                      "id": "PRRT_page1",
                      "isResolved": initial_resolved,
                      "comments": {
                          "pageInfo": {"hasNextPage": False, "endCursor": ""},
                          "nodes": [{"databaseId": 222}],
                      },
                  },
              },
          }))
          # Page 2 of reviewThreads: contains the target comment 987654.
          (root / "response-3").write_text(json.dumps({
              "data": {
                  "repository": {
                      "pullRequest": {
                          "reviewThreads": {
                              "pageInfo": {"hasNextPage": False, "endCursor": ""},
                              "nodes": [{
                                  "id": "PRRT_page2",
                                  "isResolved": initial_resolved,
                                  "comments": {
                                      "pageInfo": {"hasNextPage": False, "endCursor": ""},
                                      "nodes": [{"databaseId": 987654}],
                                  },
                              }],
                          },
                      },
                  },
              },
          }))
          # Mutation reply for PRRT_page2.
          (root / "response-4").write_text(json.dumps({
              "data": {
                  mutation_field: {
                      "thread": {"id": "PRRT_page2", "isResolved": not initial_resolved},
                  },
              },
          }))
          env = dict(
              os.environ,
              GH_STUB_DIR=str(root),
              GH_REVIEW_UNRESOLVE_GH=str(stub),
              GH_REVIEW_RESOLVE_GH=str(stub),
          )
          res = subprocess.run([bash_bin, "-eu", "-o", "pipefail", script, url], env=env, capture_output=True, text=True, timeout=5)
          assert res.returncode == 0, (script, res.returncode, res.stderr)
          assert expected_msg in res.stdout, (script, res.stdout)
          argv3 = (root / "argv-3").read_text().splitlines()
          assert "cursor=T1" in argv3, (script, argv3)
          argv4 = (root / "argv-4").read_text().splitlines()
          assert "threadId=PRRT_page2" in argv4, (script, argv4)

  def check_withdraw_approval() -> None:
      # 1. Dismisses only viewer's own APPROVED review (ignoring another user's APPROVED review).
      with tempfile.TemporaryDirectory() as directory:
          root = Path(directory)
          stub = write_stub(root)
          (root / "response-1").write_text(json.dumps({
              "data": {
                  "viewer": {"login": "sith-zannah"},
                  "repository": {
                      "pullRequest": {
                          "reviews": {
                              "pageInfo": {"hasNextPage": False, "endCursor": ""},
                              "nodes": [
                                  {
                                      "id": "PRR_other",
                                      "databaseId": 1001,
                                      "author": {"login": "sith-skrye"},
                                      "state": "APPROVED",
                                  },
                                  {
                                      "id": "PRR_self",
                                      "databaseId": 1002,
                                      "author": {"login": "sith-zannah"},
                                      "state": "APPROVED",
                                  },
                              ],
                          },
                      },
                  },
              },
          }))
          (root / "response-2").write_text(json.dumps({
              "data": {
                  "dismissPullRequestReview": {
                      "pullRequestReview": {"id": "PRR_self", "state": "DISMISSED"},
                  },
              },
          }))
          env = dict(
              os.environ,
              GH_STUB_DIR=str(root),
              GH_REVIEW_WITHDRAW_APPROVAL_GH=str(stub),
          )
          res = subprocess.run(
              [bash_bin, "-eu", "-o", "pipefail", withdraw_script, "https://github.com/owner/repo/pull/42", "--message", "Custom withdrawal reason"],
              env=env,
              capture_output=True,
              text=True,
              timeout=5,
          )
          assert res.returncode == 0, (res.returncode, res.stderr)
          assert "dismissed APPROVED review PRR_self by sith-zannah" in res.stdout, res.stdout
          argv2 = (root / "argv-2").read_text().splitlines()
          assert "reviewId=PRR_self" in argv2, argv2
          assert "reviewId=PRR_other" not in argv2, argv2
          assert "message=Custom withdrawal reason" in argv2, argv2

      # 2. Exits 0 without mutating when viewer has no APPROVED review (even if another user has one).
      with tempfile.TemporaryDirectory() as directory:
          root = Path(directory)
          stub = write_stub(root)
          (root / "response-1").write_text(json.dumps({
              "data": {
                  "viewer": {"login": "sith-zannah"},
                  "repository": {
                      "pullRequest": {
                          "reviews": {
                              "pageInfo": {"hasNextPage": False, "endCursor": ""},
                              "nodes": [
                                  {
                                      "id": "PRR_other",
                                      "databaseId": 1001,
                                      "author": {"login": "sith-skrye"},
                                      "state": "APPROVED",
                                  },
                              ],
                          },
                      },
                  },
              },
          }))
          env = dict(
              os.environ,
              GH_STUB_DIR=str(root),
              GH_REVIEW_WITHDRAW_APPROVAL_GH=str(stub),
          )
          res = subprocess.run(
              [bash_bin, "-eu", "-o", "pipefail", withdraw_script, "owner/repo#42"],
              env=env,
              capture_output=True,
              text=True,
              timeout=5,
          )
          assert res.returncode == 0, (res.returncode, res.stderr)
          assert "sith-zannah has no APPROVED reviews on owner/repo pull request 42" in res.stdout, res.stdout
          assert len((root / "calls").read_text().splitlines()) == 1

  check_pagination(unresolve_script, True, "unresolveReviewThread", "unresolved review thread PRRT_page2")
  check_pagination(resolve_script, False, "resolveReviewThread", "resolved review thread PRRT_page2")
  check_withdraw_approval()
  print("gh-review-unresolve, gh-review-resolve, and gh-review-withdraw-approval checks passed.")
  PY
  PYTHONPATH=${../../home-manager/_mixins/agentic/moltis/mcp-cli-migration} PYTHONDONTWRITEBYTECODE=1 ${pkgs.python3}/bin/python3 ${../../home-manager/_mixins/agentic/moltis/linear-token}/test_linear_token.py ${lib.getExe mcporter} ${lib.getExe pkgs.mcp-proxy}
  PYTHONDONTWRITEBYTECODE=1 ${pkgs.python3}/bin/python3 - ${lib.getExe cloudflareWrapper} ${lib.getExe pkgs.mcp-proxy} <<'PY'
  import json
  import os
  from pathlib import Path
  import subprocess
  import sys
  import tempfile

  cloudflare_bin, proxy_bin = sys.argv[1:3]
  template = Path(cloudflare_bin).read_text()
  with tempfile.TemporaryDirectory() as directory:
      root = Path(directory)
      token_file = root / "cloudflare-token"
      token_file.write_text("synthetic-cloudflare")
      poison = root / "poison-site-packages" / "pydantic_core"
      poison.mkdir(parents=True)
      (poison / "__init__.py").write_text("raise RuntimeError('poisoned PYTHONPATH')\n")
      probe = root / "probe"
      probe.write_text(
          f"#!{sys.executable}\nimport json, os, sys\n"
          "print(json.dumps({k: os.environ.get(k) for k in ("
          "'API_ACCESS_TOKEN', 'PYTHONPATH', 'PYTHONHOME', '_PYTHON_HOST_PLATFORM', '_PYTHON_SYSCONFIGDATA_NAME')}))\n"
      )
      probe.chmod(0o700)
      probe_wrapper = root / "cloudflare-probe"
      probe_wrapper.write_text(
          template.replace("/synthetic/cloudflare-token", str(token_file)).replace(proxy_bin, str(probe))
      )
      probe_wrapper.chmod(0o700)
      ambient = {
          "HOME": directory,
          "PATH": os.defpath,
          "PYTHONPATH": f"/nonexistent/python3.14/site-packages:{poison.parent}",
          "PYTHONHOME": "/nonexistent/python3.14",
          "_PYTHON_HOST_PLATFORM": "linux-x86_64",
          "_PYTHON_SYSCONFIGDATA_NAME": "_sysconfigdata__linux_x86_64-linux-gnu",
      }
      probe_result = subprocess.run([str(probe_wrapper)], env=ambient, capture_output=True, text=True, timeout=5, check=True)
      observed = json.loads(probe_result.stdout)
      assert observed == {
          "API_ACCESS_TOKEN": "synthetic-cloudflare",
          "PYTHONPATH": None,
          "PYTHONHOME": None,
          "_PYTHON_HOST_PLATFORM": None,
          "_PYTHON_SYSCONFIGDATA_NAME": None,
      }, observed
  print("cloudflare-api PYTHONPATH isolation checks passed.")
  PY
  touch "$out"
''
