# Skill checks

Run the trigger check for a new skill and after any description edit. These are manual checks. Record the queries and results in the change report, and do not commit them.

## Trigger check

1. Write six user messages that do not name the skill: three that should load it, and three near-misses that should not. Aim at least one near-miss at the nearest neighbouring skill.
2. Run each message once in a fresh session on Claude Code and on Codex. Codex shortens descriptions one by one when its catalogue is full. The Moltis budget is smaller, but Moltis keeps every description or drops all of them, so the catalogue check covers Moltis.
3. Pass when each should-load message loads the skill and no near-miss loads it.
4. On a miss, change the intent categories in the description. Do not add the missed phrase.

For a skill that collides with a neighbour, run the 20-query loop once (8 to 10 should-load, 8 to 10 near-miss, three runs each), with the Claude Code `skill-creator` plugin or the agentskills.io procedure.

## Body check

Run one realistic task in a fresh session with the skill and again without it. Keep a rule only if the result changes.

## Catalogue check

After you add a skill or a command, or lengthen a description, measure the Codex catalogue. Codex lists each skill and command as `- {name}: {description} (file: {path})` and charges `ceil((bytes + 1) / 4)` tokens per line. Above 10,000 tokens, Codex shortens descriptions on every model without a warning, and no setting raises the limit. This estimate counts full paths, so it is slightly higher than the Codex count:

```sh
python3 - <<'EOF'
import math, pathlib, re
root = pathlib.Path.home() / ".codex/skills"
total = 0
for f in sorted(root.glob("*/SKILL.md")):
    t = f.read_text()
    name = re.search(r'^name:\s*"?([^"\n]+)', t, re.M).group(1)
    m = re.search(r'^description:\s*"?(.*?)"?$', t, re.M)
    line = f"- {name}: {m.group(1) if m else ''} (file: {f})"
    total += math.ceil((len(line.encode()) + 1) / 4)
print(total, "of 10000 tokens")
EOF
```

The installed tree changes only after activation. When the total is above 9,500 tokens, shorten the longest descriptions to the 250-character rule before you add more.

On a Moltis host, also sum the rendered Moltis entries, `<skill name="{name}" source="skill">\n{description}\n</skill>\n`, against 30,000 bytes. The 467 bytes added at the start are the activation text and the wrapper tags. Above 30,000 bytes, Moltis drops every description:

```sh
python3 - <<'EOF'
import json, pathlib, re
root = pathlib.Path.home() / ".moltis/skills"
total = 467
for f in sorted(root.glob("*/SKILL.md")):
    t = f.read_text()
    def field(k):
        m = re.search(rf'^{k}:\s*(.*)$', t, re.M)
        v = m.group(1).strip() if m else ""
        return json.loads(v) if v.startswith('"') else v
    total += len(f'<skill name="{field("name")}" source="skill">\n{field("description")}\n</skill>\n'.encode())
print(total, "of 30000 bytes")
EOF
```

Run `/skill-doctor` in Claude Code to see the context cost and use count of each skill. A skill that is never used is a candidate to merge or remove.
