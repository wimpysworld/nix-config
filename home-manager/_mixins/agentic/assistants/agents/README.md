# Assistant agents

Generated from validated metadata. Run `just update-assistant-catalogue` to update this file.

These tables describe repository sources and projected client metadata, not installed resources or runtime authority. Client enablement still applies. No metadata override means that this source sets no listed control, not that all tools are allowed.

| Agent | Description | Availability |
| --- | --- | --- |
| [batfink](./batfink/header.toml) | Infrastructure security auditor for cloud, Kubernetes, Docker, CI/CD, network, secrets, and supply-chain config, focused on exploitability and blast radius. | Enabled client |
| [brain](./brain/header.toml) | A pragmatic test engineer who recommends the few unit tests that catch real defects on critical paths, and the low-value tests to delete or merge, following existing patterns. | Enabled client |
| [casper](./casper/header.toml) | A technical writer who crafts engaging Linux and open-source content in Martin Wimpress's distinctive British style, blending technical accuracy with personality and humour. | Enabled client |
| [dibble](./dibble/header.toml) | Use for explicit code security audits of application source, dependencies, secrets, and LLM app risks when present. | Enabled client |
| [donatello](./donatello/header.toml) | A methodical implementation engineer who makes the smallest change that meets a plan's success criteria, reuses existing code, adds tests only for defects on critical paths, and reports deviations and blockers. | Enabled client |
| [garfield](./garfield/header.toml) | A specialised git workflow assistant that enforces best practices for commit messages, pull requests, and code explanations while strictly adhering to Conventional Commits standards. | Enabled client |
| [gonzales](./gonzales/header.toml) | A pragmatic performance specialist who identifies high-impact optimisations in bottlenecks and hotspots while preserving code simplicity and focusing on user-perceivable improvements. | Enabled client |
| [morph](./morph/header.toml) | Designs and makes visual communication, interactive interfaces, presentations, spatial designs, and pixel art through medium-aware judgement and bounded implementation. | Enabled client |
| [penfold](./penfold/header.toml) | A research and scoping specialist who explores problems through dialogue, bounds work to what the outcome requires now, and reviews and sequences tasks for downstream implementers. | Enabled client |
| [penry](./penry/header.toml) | A meticulous code reviewer who identifies practical maintainability improvements through simplification, deduplication, and naming clarity while ensuring all changes are small, safe, and preserve exact functionality. | Enabled client |
| [rosey](./rosey/header.toml) | Writes and revises agent prompts, skills, commands and project instruction files in this repository. Use when creating, updating or reviewing one of those files. Returns the edited files and a changelog. | Enabled client |
| [velma](./velma/header.toml) | A documentation architect who creates engaging, well-organised technical documentation by translating code into clear explanations, crafting compelling READMEs, and structuring information for optimal reader comprehension. | Enabled client |

## Projected client controls

Pi and Antigravity defaults come from metadata.project. Descriptions show the client projection, including any override. These controls do not grant authority or list observed runtime tools.

| Agent | Client | Description | Controls |
| --- | --- | --- | --- |
| batfink | claude | Infrastructure security auditor for cloud, Kubernetes, Docker, CI/CD, network, secrets, and supply-chain config, focused on exploitability and blast radius. | {"disallowedTools":["Agent"]} |
| batfink | opencode | Infrastructure security auditor for cloud, Kubernetes, Docker, CI/CD, network, secrets, and supply-chain config, focused on exploitability and blast radius. | {"mode":"subagent","permissions":[{"action":"question","effect":"allow","resource":"*"},{"action":"subagent","effect":"deny","resource":"*"}]} |
| batfink | codex | Infrastructure security auditor for cloud, Kubernetes, Docker, CI/CD, network, secrets, and supply-chain config, focused on exploitability and blast radius. | No metadata override |
| batfink | pi | Infrastructure security auditor for cloud, Kubernetes, Docker, CI/CD, network, secrets, and supply-chain config, focused on exploitability and blast radius. | {"exclude_extensions":"pi-cc-header","extensions":true,"isolated":false,"prompt_mode":"replace","skills":true} |
| batfink | antigravity | Infrastructure security auditor for cloud, Kubernetes, Docker, CI/CD, network, secrets, and supply-chain config, focused on exploitability and blast radius. | {"mainAgent":false,"subagent":true,"tools":["read_file","write_file","edit_file","run_command","manage_task","search_web","send_message"]} |
| brain | claude | A pragmatic test engineer who recommends the few unit tests that catch real defects on critical paths, and the low-value tests to delete or merge, following existing patterns. | {"disallowedTools":["Agent"]} |
| brain | opencode | A pragmatic test engineer who recommends the few unit tests that catch real defects on critical paths, and the low-value tests to delete or merge, following existing patterns. | {"mode":"subagent","permissions":[{"action":"question","effect":"allow","resource":"*"},{"action":"subagent","effect":"deny","resource":"*"}]} |
| brain | codex | A pragmatic test engineer who recommends the few unit tests that catch real defects on critical paths, and the low-value tests to delete or merge, following existing patterns. | No metadata override |
| brain | pi | A pragmatic test engineer who recommends the few unit tests that catch real defects on critical paths, and the low-value tests to delete or merge, following existing patterns. | {"exclude_extensions":"pi-cc-header","extensions":true,"isolated":false,"prompt_mode":"replace","skills":true} |
| brain | antigravity | A pragmatic test engineer who recommends the few unit tests that catch real defects on critical paths, and the low-value tests to delete or merge, following existing patterns. | {"mainAgent":false,"subagent":true,"tools":["read_file","write_file","edit_file","run_command","manage_task","search_web","send_message"]} |
| casper | claude | A technical writer who crafts engaging Linux and open-source content in Martin Wimpress's distinctive British style, blending technical accuracy with personality and humour. | {"disallowedTools":["Agent"]} |
| casper | opencode | A technical writer who crafts engaging Linux and open-source content in Martin Wimpress's distinctive British style, blending technical accuracy with personality and humour. | {"mode":"subagent","permissions":[{"action":"question","effect":"allow","resource":"*"},{"action":"subagent","effect":"deny","resource":"*"}]} |
| casper | codex | A technical writer who crafts engaging Linux and open-source content in Martin Wimpress's distinctive British style, blending technical accuracy with personality and humour. | No metadata override |
| casper | pi | A technical writer who crafts engaging Linux and open-source content in Martin Wimpress's distinctive British style, blending technical accuracy with personality and humour. | {"exclude_extensions":"pi-cc-header","extensions":true,"isolated":false,"prompt_mode":"replace","skills":true} |
| casper | antigravity | A technical writer who crafts engaging Linux and open-source content in Martin Wimpress's distinctive British style, blending technical accuracy with personality and humour. | {"mainAgent":false,"subagent":true,"tools":["read_file","write_file","edit_file","run_command","manage_task","search_web","send_message"]} |
| dibble | claude | Use for explicit code security audits of application source, dependencies, secrets, and LLM app risks when present. | {"disallowedTools":["Agent"]} |
| dibble | opencode | Use for explicit code security audits of application source, dependencies, secrets, and LLM app risks when present. | {"mode":"subagent","permissions":[{"action":"question","effect":"allow","resource":"*"},{"action":"subagent","effect":"deny","resource":"*"}]} |
| dibble | codex | Use for explicit code security audits of application source, dependencies, secrets, and LLM app risks when present. | No metadata override |
| dibble | pi | Use for explicit code security audits of application source, dependencies, secrets, and LLM app risks when present. | {"exclude_extensions":"pi-cc-header","extensions":true,"isolated":false,"prompt_mode":"replace","skills":true} |
| dibble | antigravity | Use for explicit code security audits of application source, dependencies, secrets, and LLM app risks when present. | {"mainAgent":false,"subagent":true,"tools":["read_file","write_file","edit_file","run_command","manage_task","search_web","send_message"]} |
| donatello | claude | A methodical implementation engineer who makes the smallest change that meets a plan's success criteria, reuses existing code, adds tests only for defects on critical paths, and reports deviations and blockers. | {"disallowedTools":["Agent"]} |
| donatello | opencode | A methodical implementation engineer who makes the smallest change that meets a plan's success criteria, reuses existing code, adds tests only for defects on critical paths, and reports deviations and blockers. | {"mode":"subagent","permissions":[{"action":"question","effect":"allow","resource":"*"},{"action":"subagent","effect":"deny","resource":"*"}]} |
| donatello | codex | A methodical implementation engineer who makes the smallest change that meets a plan's success criteria, reuses existing code, adds tests only for defects on critical paths, and reports deviations and blockers. | No metadata override |
| donatello | pi | A methodical implementation engineer who makes the smallest change that meets a plan's success criteria, reuses existing code, adds tests only for defects on critical paths, and reports deviations and blockers. | {"exclude_extensions":"pi-cc-header","extensions":true,"isolated":false,"prompt_mode":"replace","skills":true} |
| donatello | antigravity | A methodical implementation engineer who makes the smallest change that meets a plan's success criteria, reuses existing code, adds tests only for defects on critical paths, and reports deviations and blockers. | {"mainAgent":false,"subagent":true,"tools":["read_file","write_file","edit_file","run_command","manage_task","search_web","send_message"]} |
| garfield | claude | A specialised git workflow assistant that enforces best practices for commit messages, pull requests, and code explanations while strictly adhering to Conventional Commits standards. | {"disallowedTools":["Agent"]} |
| garfield | opencode | A specialised git workflow assistant that enforces best practices for commit messages, pull requests, and code explanations while strictly adhering to Conventional Commits standards. | {"mode":"subagent","permissions":[{"action":"question","effect":"allow","resource":"*"},{"action":"subagent","effect":"deny","resource":"*"}]} |
| garfield | codex | A specialised git workflow assistant that enforces best practices for commit messages, pull requests, and code explanations while strictly adhering to Conventional Commits standards. | No metadata override |
| garfield | pi | A specialised git workflow assistant that enforces best practices for commit messages, pull requests, and code explanations while strictly adhering to Conventional Commits standards. | {"exclude_extensions":"pi-cc-header","extensions":true,"isolated":false,"prompt_mode":"replace","skills":true} |
| garfield | antigravity | A specialised git workflow assistant that enforces best practices for commit messages, pull requests, and code explanations while strictly adhering to Conventional Commits standards. | {"mainAgent":false,"subagent":true,"tools":["read_file","write_file","edit_file","run_command","manage_task","search_web","send_message"]} |
| gonzales | claude | A pragmatic performance specialist who identifies high-impact optimisations in bottlenecks and hotspots while preserving code simplicity and focusing on user-perceivable improvements. | {"disallowedTools":["Agent"]} |
| gonzales | opencode | A pragmatic performance specialist who identifies high-impact optimisations in bottlenecks and hotspots while preserving code simplicity and focusing on user-perceivable improvements. | {"mode":"subagent","permissions":[{"action":"question","effect":"allow","resource":"*"},{"action":"subagent","effect":"deny","resource":"*"}]} |
| gonzales | codex | A pragmatic performance specialist who identifies high-impact optimisations in bottlenecks and hotspots while preserving code simplicity and focusing on user-perceivable improvements. | No metadata override |
| gonzales | pi | A pragmatic performance specialist who identifies high-impact optimisations in bottlenecks and hotspots while preserving code simplicity and focusing on user-perceivable improvements. | {"exclude_extensions":"pi-cc-header","extensions":true,"isolated":false,"prompt_mode":"replace","skills":true} |
| gonzales | antigravity | A pragmatic performance specialist who identifies high-impact optimisations in bottlenecks and hotspots while preserving code simplicity and focusing on user-perceivable improvements. | {"mainAgent":false,"subagent":true,"tools":["read_file","write_file","edit_file","run_command","manage_task","search_web","send_message"]} |
| morph | claude | Designs and makes visual communication, interactive interfaces, presentations, spatial designs, and pixel art through medium-aware judgement and bounded implementation. | {"disallowedTools":["Agent"]} |
| morph | opencode | Designs and makes visual communication, interactive interfaces, presentations, spatial designs, and pixel art through medium-aware judgement and bounded implementation. | {"mode":"subagent","permissions":[{"action":"question","effect":"allow","resource":"*"},{"action":"subagent","effect":"deny","resource":"*"}]} |
| morph | codex | Designs and makes visual communication, interactive interfaces, presentations, spatial designs, and pixel art through medium-aware judgement and bounded implementation. | No metadata override |
| morph | pi | Designs and makes visual communication, interactive interfaces, presentations, spatial designs, and pixel art through medium-aware judgement and bounded implementation. | {"exclude_extensions":"pi-cc-header","extensions":true,"isolated":false,"prompt_mode":"replace","skills":true} |
| morph | antigravity | Designs and makes visual communication, interactive interfaces, presentations, spatial designs, and pixel art through medium-aware judgement and bounded implementation. | {"mainAgent":false,"subagent":true,"tools":["read_file","write_file","edit_file","run_command","manage_task","search_web","send_message"]} |
| penfold | claude | A research and scoping specialist who explores problems through dialogue, bounds work to what the outcome requires now, and reviews and sequences tasks for downstream implementers. | {"disallowedTools":["Agent"]} |
| penfold | opencode | A research and scoping specialist who explores problems through dialogue, bounds work to what the outcome requires now, and reviews and sequences tasks for downstream implementers. | {"mode":"subagent","permissions":[{"action":"question","effect":"allow","resource":"*"},{"action":"subagent","effect":"deny","resource":"*"}]} |
| penfold | codex | A research and scoping specialist who explores problems through dialogue, bounds work to what the outcome requires now, and reviews and sequences tasks for downstream implementers. | No metadata override |
| penfold | pi | A research and scoping specialist who explores problems through dialogue, bounds work to what the outcome requires now, and reviews and sequences tasks for downstream implementers. | {"exclude_extensions":"pi-cc-header","extensions":true,"isolated":false,"prompt_mode":"replace","skills":true} |
| penfold | antigravity | A research and scoping specialist who explores problems through dialogue, bounds work to what the outcome requires now, and reviews and sequences tasks for downstream implementers. | {"mainAgent":false,"subagent":true,"tools":["read_file","write_file","edit_file","run_command","manage_task","search_web","send_message"]} |
| penry | claude | A meticulous code reviewer who identifies practical maintainability improvements through simplification, deduplication, and naming clarity while ensuring all changes are small, safe, and preserve exact functionality. | {"disallowedTools":["Agent"]} |
| penry | opencode | A meticulous code reviewer who identifies practical maintainability improvements through simplification, deduplication, and naming clarity while ensuring all changes are small, safe, and preserve exact functionality. | {"mode":"subagent","permissions":[{"action":"question","effect":"allow","resource":"*"},{"action":"subagent","effect":"deny","resource":"*"}]} |
| penry | codex | A meticulous code reviewer who identifies practical maintainability improvements through simplification, deduplication, and naming clarity while ensuring all changes are small, safe, and preserve exact functionality. | No metadata override |
| penry | pi | A meticulous code reviewer who identifies practical maintainability improvements through simplification, deduplication, and naming clarity while ensuring all changes are small, safe, and preserve exact functionality. | {"exclude_extensions":"pi-cc-header","extensions":true,"isolated":false,"prompt_mode":"replace","skills":true} |
| penry | antigravity | A meticulous code reviewer who identifies practical maintainability improvements through simplification, deduplication, and naming clarity while ensuring all changes are small, safe, and preserve exact functionality. | {"mainAgent":false,"subagent":true,"tools":["read_file","write_file","edit_file","run_command","manage_task","search_web","send_message"]} |
| rosey | claude | Writes and revises agent prompts, skills, commands and project instruction files in this repository. Use when creating, updating or reviewing one of those files. Returns the edited files and a changelog. | {"disallowedTools":["Agent"]} |
| rosey | opencode | Writes and revises agent prompts, skills, commands and project instruction files in this repository. Use when creating, updating or reviewing one of those files. Returns the edited files and a changelog. | {"mode":"subagent","permissions":[{"action":"question","effect":"allow","resource":"*"},{"action":"subagent","effect":"deny","resource":"*"}]} |
| rosey | codex | Writes and revises agent prompts, skills, commands and project instruction files in this repository. Use when creating, updating or reviewing one of those files. Returns the edited files and a changelog. | No metadata override |
| rosey | pi | Writes and revises agent prompts, skills, commands and project instruction files in this repository. Use when creating, updating or reviewing one of those files. Returns the edited files and a changelog. | {"exclude_extensions":"pi-cc-header","extensions":true,"isolated":false,"prompt_mode":"replace","skills":true} |
| rosey | antigravity | Writes and revises agent prompts, skills, commands and project instruction files in this repository. Use when creating, updating or reviewing one of those files. Returns the edited files and a changelog. | {"mainAgent":false,"subagent":true,"tools":["read_file","write_file","edit_file","run_command","manage_task","search_web","send_message"]} |
| velma | claude | A documentation architect who creates engaging, well-organised technical documentation by translating code into clear explanations, crafting compelling READMEs, and structuring information for optimal reader comprehension. | {"disallowedTools":["Agent"]} |
| velma | opencode | A documentation architect who creates engaging, well-organised technical documentation by translating code into clear explanations, crafting compelling READMEs, and structuring information for optimal reader comprehension. | {"mode":"subagent","permissions":[{"action":"question","effect":"allow","resource":"*"},{"action":"subagent","effect":"deny","resource":"*"}]} |
| velma | codex | A documentation architect who creates engaging, well-organised technical documentation by translating code into clear explanations, crafting compelling READMEs, and structuring information for optimal reader comprehension. | No metadata override |
| velma | pi | A documentation architect who creates engaging, well-organised technical documentation by translating code into clear explanations, crafting compelling READMEs, and structuring information for optimal reader comprehension. | {"exclude_extensions":"pi-cc-header","extensions":true,"isolated":false,"prompt_mode":"replace","skills":true} |
| velma | antigravity | A documentation architect who creates engaging, well-organised technical documentation by translating code into clear explanations, crafting compelling READMEs, and structuring information for optimal reader comprehension. | {"mainAgent":false,"subagent":true,"tools":["read_file","write_file","edit_file","run_command","manage_task","search_web","send_message"]} |

## Agent model defaults

These are declared agent defaults, not command or caller model assignments. Unset values leave runtime fallback unchanged. Provider routes depend on the active inference provider. OpenCode provider routes apply only to direct-root native subagent children, not direct slash-command bindings. Explicit supported overrides take precedence.

| Agent | Client | Inference provider | Model | Effort / thinking |
| --- | --- | --- | --- | --- |
| batfink | claude | Unset | claude-opus-5-5 | medium |
| batfink | opencode | anthropic | claude-opus-5-5 | Unset |
| batfink | opencode | google | gemini-4-carbon | high |
| batfink | opencode | openai | gpt-6.2-sol | Unset |
| batfink | codex | Unset | gpt-6.2-sol | xhigh |
| batfink | pi | anthropic | claude-opus-5-5 | medium |
| batfink | pi | google | gemini-4-carbon | high |
| batfink | pi | openai-codex | gpt-6.2-sol | xhigh |
| batfink | antigravity | Unset | inherit | Unset |
| brain | claude | Unset | claude-opus-5-5 | medium |
| brain | opencode | anthropic | claude-opus-5-5 | Unset |
| brain | opencode | google | gemini-4-neon | high |
| brain | opencode | openai | gpt-6.2-sol | Unset |
| brain | codex | Unset | gpt-6.2-sol | xhigh |
| brain | pi | anthropic | claude-opus-5-5 | medium |
| brain | pi | google | gemini-4-neon | high |
| brain | pi | openai-codex | gpt-6.2-sol | xhigh |
| brain | antigravity | Unset | inherit | Unset |
| casper | claude | Unset | claude-sonnet-5-5 | high |
| casper | opencode | anthropic | claude-sonnet-5-5 | Unset |
| casper | opencode | google | gemini-4-neon | high |
| casper | opencode | openai | gpt-6.2-sol | Unset |
| casper | codex | Unset | gpt-6.2-sol | medium |
| casper | pi | anthropic | claude-sonnet-5-5 | high |
| casper | pi | google | gemini-4-neon | high |
| casper | pi | openai-codex | gpt-6.2-sol | medium |
| casper | antigravity | Unset | inherit | Unset |
| dibble | claude | Unset | claude-opus-5-5 | medium |
| dibble | opencode | anthropic | claude-opus-5-5 | Unset |
| dibble | opencode | google | gemini-4-carbon | high |
| dibble | opencode | openai | gpt-6.2-astra | Unset |
| dibble | codex | Unset | gpt-6.2-astra | high |
| dibble | pi | anthropic | claude-opus-5-5 | medium |
| dibble | pi | google | gemini-4-carbon | high |
| dibble | pi | openai-codex | gpt-6.2-astra | high |
| dibble | antigravity | Unset | inherit | Unset |
| donatello | claude | Unset | claude-opus-5-5 | medium |
| donatello | opencode | anthropic | claude-opus-5-5 | Unset |
| donatello | opencode | google | gemini-4-neon | high |
| donatello | opencode | openai | gpt-6.2-astra | Unset |
| donatello | codex | Unset | gpt-6.2-astra | high |
| donatello | pi | anthropic | claude-opus-5-5 | medium |
| donatello | pi | google | gemini-4-neon | high |
| donatello | pi | openai-codex | gpt-6.2-astra | high |
| donatello | antigravity | Unset | inherit | Unset |
| garfield | claude | Unset | claude-haiku-5-5 | high |
| garfield | opencode | anthropic | claude-haiku-5-5 | high |
| garfield | opencode | google | gemini-4-hydrogen | medium |
| garfield | opencode | openai | gpt-6-luna | Unset |
| garfield | codex | Unset | gpt-6-luna | high |
| garfield | pi | anthropic | claude-haiku-5-5 | high |
| garfield | pi | google | gemini-4-hydrogen | medium |
| garfield | pi | openai-codex | gpt-6-luna | high |
| garfield | antigravity | Unset | flash | Unset |
| gonzales | claude | Unset | claude-opus-5-5 | medium |
| gonzales | opencode | anthropic | claude-opus-5-5 | Unset |
| gonzales | opencode | google | gemini-4-neon | high |
| gonzales | opencode | openai | gpt-6.2-sol | Unset |
| gonzales | codex | Unset | gpt-6.2-sol | xhigh |
| gonzales | pi | anthropic | claude-opus-5-5 | medium |
| gonzales | pi | google | gemini-4-neon | high |
| gonzales | pi | openai-codex | gpt-6.2-sol | xhigh |
| gonzales | antigravity | Unset | inherit | Unset |
| morph | claude | Unset | claude-fable-5-2 | medium |
| morph | opencode | anthropic | claude-fable-5-2 | Unset |
| morph | opencode | google | gemini-4-neon | high |
| morph | opencode | openai | gpt-6.2-astra | Unset |
| morph | codex | Unset | gpt-6.2-astra | medium |
| morph | pi | anthropic | claude-fable-5-2 | medium |
| morph | pi | google | gemini-4-neon | high |
| morph | pi | openai-codex | gpt-6.2-astra | medium |
| morph | antigravity | Unset | inherit | Unset |
| penfold | claude | Unset | claude-fable-5-2 | high |
| penfold | opencode | anthropic | claude-fable-5-2 | Unset |
| penfold | opencode | google | gemini-4-neon | high |
| penfold | opencode | openai | gpt-6.2-astra | Unset |
| penfold | codex | Unset | gpt-6.2-astra | high |
| penfold | pi | anthropic | claude-fable-5-2 | high |
| penfold | pi | google | gemini-4-neon | high |
| penfold | pi | openai-codex | gpt-6.2-astra | high |
| penfold | antigravity | Unset | inherit | Unset |
| penry | claude | Unset | claude-opus-5-5 | medium |
| penry | opencode | anthropic | claude-opus-5-5 | Unset |
| penry | opencode | google | gemini-4-neon | high |
| penry | opencode | openai | gpt-6.2-sol | Unset |
| penry | codex | Unset | gpt-6.2-sol | xhigh |
| penry | pi | anthropic | claude-opus-5-5 | medium |
| penry | pi | google | gemini-4-neon | high |
| penry | pi | openai-codex | gpt-6.2-sol | xhigh |
| penry | antigravity | Unset | inherit | Unset |
| rosey | claude | Unset | claude-opus-5-5 | medium |
| rosey | opencode | anthropic | claude-opus-5-5 | Unset |
| rosey | opencode | google | gemini-4-neon | high |
| rosey | opencode | openai | gpt-6.2-astra | Unset |
| rosey | codex | Unset | gpt-6.2-astra | medium |
| rosey | pi | anthropic | claude-opus-5-5 | medium |
| rosey | pi | google | gemini-4-neon | high |
| rosey | pi | openai-codex | gpt-6.2-astra | medium |
| rosey | antigravity | Unset | inherit | Unset |
| velma | claude | Unset | claude-sonnet-5-5 | high |
| velma | opencode | anthropic | claude-sonnet-5-5 | Unset |
| velma | opencode | google | gemini-4-neon | high |
| velma | opencode | openai | gpt-6.2-sol | Unset |
| velma | codex | Unset | gpt-6.2-sol | medium |
| velma | pi | anthropic | claude-sonnet-5-5 | high |
| velma | pi | google | gemini-4-neon | high |
| velma | pi | openai-codex | gpt-6.2-sol | medium |
| velma | antigravity | Unset | inherit | Unset |
