import { createAgentSession, type ExtensionAPI } from "@earendil-works/pi-coding-agent";
import goalExtension from "@goalXSource@/extensions/goal.ts";
import type { runGoalCompletionAuditor } from "@goalXSource@/extensions/goal-auditor.ts";

export default async function goalX(pi: ExtensionAPI) {
  await goalExtension(pi, {
    async runCompletionAuditor(args: Parameters<typeof runGoalCompletionAuditor>[0]) {
      const { runGoalCompletionAuditor } = await import("@goalXSource@/extensions/goal-auditor.ts");
      // The auditor does not inherit the main session's tool policy.
      return runGoalCompletionAuditor({
        ...args,
        settings: { ...args.settings, auditorProjectResources: false },
        createSession: (options) =>
          createAgentSession({ ...options, tools: ["read", "grep", "find", "ls"] }),
      });
    },
  });
}
