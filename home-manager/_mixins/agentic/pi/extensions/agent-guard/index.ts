import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

// Worker rule of the shared agent guard (claude-code/agent-guard.nix). Pi has
// no worker flag at hook time: a session header's `parentSession` also marks
// a fork. pi-subagents registers `Agent` only in the root session and excludes
// it from every child, so a session without `Agent` is a worker.
const agentCli = new RegExp(@agentCli@);
// pi-tasks starts sub-agents from tasks with an `agentType`.
const launchTools = new Set(["TaskCreate", "TaskExecute"]);
const reason = "Workers cannot start agents. Return a request to your coordinator with the scope and evidence for the extra work.";

export default function agentGuard(pi: ExtensionAPI): void {
  pi.on("tool_call", (event) => {
    const launches = launchTools.has(event.toolName)
      || (event.toolName === "bash" && agentCli.test(String(event.input.command ?? "")));
    if (launches && !pi.getAllTools().some((tool) => tool.name === "Agent")) {
      return { block: true, reason };
    }
    return undefined;
  });
}
