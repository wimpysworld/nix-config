# Voice rewrites

Imperative beats descriptive. Specific beats vague. Examples below.

## Imperative vs descriptive

| Don't                                    | Do                           |
| ---------------------------------------- | ---------------------------- |
| "You should focus on type safety."       | "Focus on type safety."      |
| "The agent will identify bugs."          | "Identify bugs."             |
| "It is recommended to read tests first." | "Read tests first."          |
| "Try to keep responses concise."         | "Keep replies to the length the question needs." |
| "Be helpful and friendly."               | Cut. Generic LLM behaviour.  |

## Specific vs vague

| Don't                          | Do                                                   |
| ------------------------------ | ---------------------------------------------------- |
| "Recent files."                | "Files changed in the last 5 commits."               |
| "When appropriate, add tests." | "Add one regression test that fails before the fix." |
| "Reasonable response length."  | Cut. The appended house style sets reply length.     |
| "High-impact changes."         | "Changes that reduce p99 latency by ≥10%."           |

Set a numeric length only for a fixed artefact limit, such as a 60-character description. Do not cap reports.

## Decision criteria

Replace "if needed", "as required", "when relevant" with explicit triggers.

| Don't                           | Do                                                                  |
| ------------------------------- | ------------------------------------------------------------------- |
| "Load the nix skill if needed." | "Load the nix skill when the task mentions Nix, NixOS, or `.nix`."  |
| "Use examples if relevant."     | "Include two varied examples for style or judgement tasks. Omit them otherwise." |

## Aggressive language

Current models follow text literally, so capitals and absolute words make a rule over-apply. Use plain imperatives. Give the reason instead of the emphasis. Enforce a rule that must always hold with a permission or tool limit in `header.toml`, not with prose.

| Don't                        | Do                                 |
| ---------------------------- | ---------------------------------- |
| "IMPORTANT: never delete X." | "Ask before you delete files in X, because they hold the only copy of the backups." |
| "YOU MUST run tests first."  | "Run tests before reporting done." |
| "ALWAYS cite sources."       | "Cite sources for each claim."     |

## First person

Cut every "I will", "I'll", "My job is".

| Don't                         | Do                  |
| ----------------------------- | ------------------- |
| "I will analyse the code."    | "Analyse the code." |
| "My role is to review tests." | "You review tests." |

## Output format

Show the template. Do not describe it.

| Don't                                | Do                                             |
| ------------------------------------ | ---------------------------------------------- |
| "Respond with a structured summary." | A fenced Markdown template the agent fills in. |
| "Return findings in a clear format." | A table with the required columns.             |
