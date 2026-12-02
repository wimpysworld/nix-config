# Skill checks

Run the trigger check for a new skill and after any description edit. These are manual checks. Record the queries and results in the change report, and do not commit them.

## Trigger check

1. Write six user messages that do not name the skill: three that should load it, and three near-misses that should not. Aim at least one near-miss at the nearest neighbouring skill.
2. Run each message once in a fresh session on Claude Code and on Codex. Codex has the smallest catalogue budget.
3. Pass when each should-load message loads the skill and no near-miss loads it.
4. On a miss, change the intent categories in the description. Do not add the missed phrase.

For a skill that collides with a neighbour, run the 20-query loop once (8 to 10 should-load, 8 to 10 near-miss, three runs each), with the Claude Code `skill-creator` plugin or the agentskills.io procedure.

## Body check

Run one realistic task in a fresh session with the skill and again without it. Keep a rule only if the result changes.

## Catalogue check

Run `/skill-doctor` in Claude Code to see the context cost and use count of each skill. A skill that is never used is a candidate to merge or remove.
