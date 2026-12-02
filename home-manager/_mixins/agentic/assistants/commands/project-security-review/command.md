## Project Security Review

Find the attack paths in this project, ranked by exploitability and blast radius. Profile the project first, then run only the lanes whose surface exists. Load the `yagni` skill, so that each fix is the smallest change that closes the path. The review edits nothing.

Runs a full-project review. No arguments.

### Report Location

Before any worker starts, load and follow the `review-report-path` skill. Create a new run for the checkout target. Write the report as `security-review.md` in the derived run directory. Each worker writes its fallback findings to `<run-dir>/findings-<lane>-<area>-<worker-id>.md`, so no two files collide.

### Operating rules

- Read source, configuration and history, run the checks below, and write only the report at the derived path. Do not edit files, stage changes, or change infrastructure, secrets, workflows or runtime state.
- Run only the tools that exist locally. Record each command, its scope and its result, and list each missing tool or skipped scope.
- Triage every scanner hit. Report confirmed true positives, and dismiss each false positive with a short reason.
- Never print a secret value. Give its type, `path:line`, fingerprint or prefix, exposure in the working tree or the history, and the rotation that it needs. Treat a secret in the history as exposed.
- Record limits, such as no cloud credentials, no live cluster access, or manifests only.

### Scope

<!-- include: tailor-scope -->

This review still reports a security risk in a Tailor-managed file or setting, for example `default_workflow_permissions: write` in `.tailor.yml`. File that finding as "Fix in Tailor", never as a change to this project.

### Profile

Detect which surfaces exist: application source code, infrastructure as code (Terraform, Kubernetes, Docker and Nix hosts), CI/CD workflows, dependencies and releases, and secrets. Map the trust boundaries: internet to edge, edge to service, service to data store, CI/CD to cloud, and build to deploy.

Set the threat model from the profile:

- A hosted service: an internet attacker with no access.
- A local tool: untrusted input files and arguments.
- CI/CD: a malicious pull request author.

Record any other assumption, such as an insider or a compromised runner.

### Lanes

| Lane | Runs when | Checks | Tools |
| --- | --- | --- | --- |
| Code | Application source exists | Trace source to sink, per **Code lane** | `semgrep --config p/security-audit --config p/owasp-top-ten --config p/cwe-top-25 .` |
| Infrastructure | Terraform, Kubernetes, Docker, Compose, Helm or Nix host configuration exists | Identity and access, network exposure, storage, TLS, logging, secrets stores, per **Infrastructure lane** | `trivy config .`, `kubescape`, `kube-linter`, `hadolint`, `dockle`. `prowler` only when cloud credentials exist |
| CI/CD | Workflows exist | Least `permissions` and `GITHUB_TOKEN` scope, unsafe `pull_request_target` or `workflow_run`, untrusted `${{ }}` in `run` (route it through `env`), third-party actions not pinned to full SHAs, self-hosted runner trust, secrets in fork and pull request workflows, protected deploy environments, static cloud keys instead of OIDC, weak OIDC subject or audience | `actionlint`, `semgrep` |
| Dependencies and release | A manifest, lockfile, image or release process exists | Vulnerable, unpinned or typosquatted packages, postinstall scripts, images unpinned by digest or with an unverified base, missing SBOM, signing or provenance, no signature check at deploy | `osv-scanner scan --recursive .`, and the native audit for each manifest: `npm audit`, `pnpm audit`, `yarn npm audit`, `pip-audit`, `bundle audit`, `cargo audit`, `govulncheck ./...`, `composer audit`. `syft`, `grype` and `trivy image` where images are known |
| Secrets | Always | Plaintext secrets in the tree, the history, Terraform state or variables, Kubernetes Secrets, CI logs, image layers or generated files. Weak scope or rotation, and no certificate renewal | `gitleaks detect --source . --report-format json`, `gitleaks git --source . --report-format json` |

For each dependency finding, record the package manager, package, installed version, advisory ID, severity, exploitability and fixed version.

One lane owns each shared surface. In update automation, the CI/CD lane owns injection and tokens, and the Dependencies lane owns artefact provenance. The Secrets lane owns the file modes of decrypted secrets.

#### Code lane

Map the sources: HTTP, webhooks, command-line arguments, queues, jobs, uploads, files, environment and configuration, third-party callbacks, LLM prompts, RAG documents and tool results. Map the sinks: database queries, OS commands, file paths, templates and HTML, redirects, outbound URLs, deserialisation, authentication and authorisation decisions, logs, crypto, model calls and tool calls.

| Area | Check |
| --- | --- |
| Auth, sessions, access | Missing authn or authz, IDOR, tenant isolation, role confusion, session flaws, JWT signature and expiry, CSRF |
| Injection, parsers, files | SQL and NoSQL, OS command, code and eval, template, LDAP, XML and XXE, unsafe deserialisation, prototype pollution, path traversal, uploads, archive slip, temporary files, MIME and type checks |
| Web output | XSS, open redirect, CORS, CSP, security headers, cookie flags, context-aware encoding |
| Network | SSRF, webhook trust, outbound allowlists, TLS verification, timeouts, cleartext transport |
| Crypto and data | Weak random, hash or cipher, key storage, sensitive logs |
| Resources | Rate limits, request size, pagination, regex DoS, memory and CPU bounds, queue back-pressure |
| Native, race, logic | Buffer overflow, use-after-free, integer overflow, unsafe functions, FFI boundaries, TOCTOU, replay, double spend, client-side price or role trust, workflow order bypass, batch amplification |

Run the LLM checks only when the target uses LLMs, RAG, agents, tools, embeddings, model APIs, or libraries such as `openai`, `anthropic`, `langchain`, `llamaindex`, `transformers`, `litellm`, `mistralai` or `google-generativeai`. Otherwise state `No LLM surface found`. Classify the surface first: chatbot, RAG, tool-using agent, fine-tuning or training, LLM API, or content generation. Treat LLM input, retrieved content, tool results and model output as untrusted.

| OWASP LLM 2025 | Check |
| --- | --- |
| LLM01 Prompt Injection | Direct and indirect injection from users, retrieved content, files, websites, emails or tool results |
| LLM02 Sensitive Information Disclosure | PII, credentials, secrets or proprietary data in prompts, context, logs, responses, training data or RAG |
| LLM03 Supply Chain | Model provenance, pinned model versions, safe model loading, trusted plugins and tools, ML-BOM |
| LLM04 Data and Model Poisoning | Training or fine-tune data tampering, backdoors, poisoned RAG content, weak data review |
| LLM05 Improper Output Handling | LLM output passed to HTML, SQL, shell, code, files, URLs or APIs without validation and encoding |
| LLM06 Excessive Agency | Over-broad tools, permissions or autonomy, irreversible actions without approval, weak audit logs |
| LLM07 System Prompt Leakage | Secrets or policy in prompts, prompt extraction, guardrails enforced only by prompt text |
| LLM08 Vector and Embedding Weaknesses | Tenant isolation, permission-aware retrieval, document validation, embedding inversion or leakage |
| LLM09 Misinformation | Missing grounding, citation checks, confidence handling, human review for high-impact output |
| LLM10 Unbounded Consumption | Token, rate, cost, concurrency, recursion and model theft controls |

#### Infrastructure lane

- Cloud and Terraform: deny public access by default, restrict admin ports, use private endpoints, remove default networks, and require TLS 1.2 or later and HTTPS. Block public database, bucket, serverless, notebook and control-plane access. Use least-privilege IAM with no wildcards, and restrict `AssumeRole`, `PassRole` and service-account token minting. Encrypt storage, queues, topics, logs, backups and Terraform state, with key rotation. Enable audit, flow and data-access logs, deletion protection, soft delete and backups.
- Kubernetes: block `cluster-admin` for workloads, scope RoleBindings, and disable service-account token automount by default. Require non-root, read-only filesystems and `allowPrivilegeEscalation: false`. Block host PID, IPC and network, encrypt etcd, use default-deny NetworkPolicies, and enforce Pod Security or admission controls.
- Docker and Compose: avoid root, `latest`, privileged mode, Docker socket mounts, broad capabilities, writable root filesystems and missing `no-new-privileges`.
- Nix hosts: open firewall ports, services that listen on public interfaces, services that run as root without need, and secrets outside the secrets store.
- Blast radius: trace each viable path from the entry point to data, admin rights, persistence and spread across environments.

### Fan-out

<!-- include: project-fan-out -->

Every packet names `batfink`, one lane, its threat model and its area. Split a lane into areas only when it is too large for one worker.

### Severity

Rank by exploitability and blast radius first. Compliance can raise priority, but it does not replace an attack path. Do not mark Critical, High, Medium or Low without a viable path: a controllable entry, a reachable target, a missing or weak control, and impact.

- Critical: remote code execution, authentication bypass, mass data exposure, secret theft, admin or IAM escalation, container or cluster escape, CI/CD compromise, or a pivot across environments.
- High: a confirmed path with high impact, or one that chains with privileged access.
- Medium: a path with preconditions, authentication, or bounded impact.
- Low: a plausible flaw with low impact.
- Observation: hardening only, weak evidence, or no viable path.

Cite the relevant CWE, OWASP, CIS, NIST, NSA/CISA, SLSA or vendor guide for each finding at Medium or above, when one applies.

```markdown
### <Severity>: <Title> - `path:line`
- Reference: <CWE, OWASP, advisory ID, or hardening guide>
- Confidence: Confirmed, Probable, or needs live access
- Attack path: <source to sink, or entry point to privilege and data>
- Blast radius: <single resource, service, cluster, environment, or cross-environment>
- Evidence: <redacted code, configuration, or scanner result with its finding ID>
- Fix: <specific code, configuration, or tool change, or "Fix in Tailor">
```

### Output

1. The highest-impact attack path, in one paragraph.
2. The profile, the threat model, the lanes run, the tools run and missing, and the limits.
3. One section per surface that the profile found, with its findings by severity.
4. Repeated weak patterns that one change can fix.
5. A remediation roadmap, ordered by blast radius, then effort.

Aggregate from the worker replies. Read a findings file only when a completed worker's reply omits its findings. Write the report to the derived path, then report that path.

### Restraint

- An empty report is a valid result. When no lane finds a viable path, say so and stop.
- Skip a lane whose surface does not exist, and do not report the missing surface as a finding.
- Skip style, naming and quality issues that carry no attack path.
- Report the control gap, not the documentation that describes it. Documentation drift belongs to `project-documentation-review`.
