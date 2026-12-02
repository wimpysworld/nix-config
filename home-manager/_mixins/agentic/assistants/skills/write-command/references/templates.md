# Command templates

Use `commands/<name>/command.toml` and exactly one `command.md` or `command.sops`. `SKILL.md` owns form selection, metadata and catalogue rules.

## Form A: shim that loads a skill

This example is `commands/create-command/`. The body captures `$ARGUMENTS`, stops when it is blank, and loads the skill without duplicate doctrine.

`command.md`:

```markdown
## Create Slash Command

Load the `write-command` skill and run its **create** flow.

Command name argument: $ARGUMENTS. If it is blank, stop and report that you need the command name and its purpose.

Apply `write-command` end-to-end: form, body, `command.toml`, arguments, side effects, and client delivery. Do not duplicate that guidance here.
```

`command.toml`:

```toml
[common]
description = "Create Slash Command 🪄"
argument-hint = "[command-name]"

[compose]
agent = "rosey"
```

## Other forms

Read the real commands, not copies:

- Trivial standalone: `commands/ack/`.
- Standalone with output format: `commands/handover-fresh/`.
