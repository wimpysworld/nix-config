// Worker rule of the shared agent guard (claude-code/agent-guard.nix). OpenCode
// creates every `subagent` child session with `parentID`, and a fork records
// its source separately, so `parentID` marks a worker. The `subagent` tool
// already refuses in a worker at the default `experimental.subagent_depth` of 1.
const agentCli = new RegExp(@agentCli@);
const reason = "Workers cannot start agents. Return a request to your coordinator with the scope and evidence for the extra work.";

export default {
  id: "nix-config.agent-guard",
  async setup(ctx: any) {
    await ctx.tool.hook("execute.before", async (event: any) => {
      // `automation_create` runs a prompt or a shell command later, outside this hook.
      const launches = event.tool === "automation_create"
        || (["shell", "bash"].includes(event.tool) && agentCli.test(String(event.input?.command ?? "")));
      if (!launches) return;
      const session = await ctx.session.get({ sessionID: event.sessionID });
      if (session?.parentID) throw new Error(reason);
    });
  },
};
