// Gate: the OpenCode launcher build runs this suite in postCheck.
import { test } from "bun:test";
import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

async function fixture() {
  const root = mkdtempSync(join(tmpdir(), "opencode-tripwire-test-"));
  const decision = join(root, "decision.json");
  const payload = join(root, "payload.json");
  const scanner = join(root, "scanner");
  const rules = join(root, "rules");
  const correction = join(root, "correction");
  writeFileSync(rules, "Base rules"); writeFileSync(correction, "Correct the prose.");
  const python = Bun.which("python3");
  assert.ok(python, "The package test gate must supply Python.");
  writeFileSync(scanner, `#!${python}
import json, sys
if sys.argv[1] == "remind-brief":
    print("Rules reminder")
else:
    with open(${JSON.stringify(payload)}, "w") as f: f.write(sys.stdin.read())
    with open(${JSON.stringify(decision)}) as f: result = json.load(f)
    print(json.dumps(result))
    if sys.argv[2] == "context":
        with open(${JSON.stringify(decision)}, "w") as f:
            json.dump({"decision": "pass", "notice": ""}, f)
`, { mode: 0o755 });
  const setDecision = (value: unknown) => writeFileSync(decision, JSON.stringify(value));
  setDecision({ decision: "pass" });
  const pluginPath = join(root, "plugin.ts");
  writeFileSync(pluginPath, readFileSync(new URL("./communication-rules.ts", import.meta.url), "utf8")
    .replaceAll("@tripwireScanner@", scanner).replaceAll("@tripwireRules@", rules)
    .replaceAll("@tripwireCorrectionPrompt@", correction));
  const { default: plugin } = await import(pluginPath);
  const hooks: Record<string, Function> = {};
  const notices: any[] = [];
  let streamController: ReadableStreamDefaultController;
  let streamClosed = false;
  const stream = new ReadableStream({
    start(controller) { streamController = controller; },
    cancel() { streamClosed = true; },
  });
  const ctx = {
    location: { directory: "/project" },
    session: {
      hook: async (name: string, callback: Function) => { hooks[name] = callback; },
      synthetic: async (input: unknown) => { notices.push(input); },
      get: async ({ sessionID }: any) => ({ id: sessionID, location: { directory: "/project" } }),
      // V2 plugin client methods resolve to the bare value, not `{ data }`.
      context: async () => [{ id: "answer", type: "assistant", content: [{ type: "text", text: "Bad prose." }] }],
    },
    tool: {
      hook: async (name: string, callback: Function) => { hooks[name] = callback; },
      list: async () => [{ id: "linear_save_comment", name: "save_comment", options: { namespace: "linear" } }],
    },
    event: { subscribe: ({ signal }: any) => {
      signal.addEventListener("abort", () => {
        if (!streamClosed) streamController.close();
      }, { once: true });
      return stream;
    } },
  };
  const cleanup = await plugin.setup(ctx);
  return { hooks, notices, cleanup, setDecision, ctx,
    send: (event: unknown) => streamController.enqueue(event),
    payload: () => JSON.parse(readFileSync(payload, "utf8")),
  };
}
test("completed V2 prose is observed after display and its advice waits for the next context", async () => {
  const f = await fixture();
  f.setDecision({ decision: "advisory", notice: "Use plain words in the next reply." });
  f.send({ type: "session.step.ended", data: { sessionID: "session", assistantMessageID: "answer", finish: "stop" } });
  await settle();
  assert.equal(f.payload().message.content, "Bad prose.");
  assert.equal(f.payload().message.role, "assistant");
  assert.equal(f.notices.length, 0);
  f.setDecision({ decision: "advisory", notice: "Use plain words in the next reply." });
  const context = { sessionID: "session", system: [] };
  await f.hooks.context(context);
  assert.deepEqual(context.system, [{ type: "text", text: "Use plain words in the next reply." }]);
  await f.cleanup();
});

async function quietly<T>(run: (errors: unknown[][]) => Promise<T>) {
  const original = console.error;
  const errors: unknown[][] = [];
  console.error = (...args: unknown[]) => { errors.push(args); };
  try { return await run(errors); } finally { console.error = original; }
}
const settle = () => new Promise<void>((resolve) => setImmediate(resolve));
const sessionHooks = ["context"];

test("a failed observation on one turn leaves later turns working", () => quietly(async (errors) => {
  const f = await fixture();
  try {
    f.ctx.session.context = async () => [];
    f.send({ type: "session.step.ended", data: { sessionID: "session", assistantMessageID: "answer", finish: "stop" } });
    await settle(); await settle();
    assert.ok(errors.some((args) => String(args[0]).startsWith("Communication Rules:")));
    f.ctx.session.context = async () => [{ id: "second", type: "assistant", content: [{ type: "text", text: "Bad prose." }] }];
    for (const hook of sessionHooks) await f.hooks[hook]({ sessionID: "session", system: [] });
    await f.hooks["execute.before"]({ tool: "write", input: {}, sessionID: "session" });
    f.setDecision({ decision: "advisory", notice: "Use plain words." });
    f.send({ type: "session.step.ended", data: { sessionID: "session", assistantMessageID: "second", finish: "stop" } });
    await settle();
    assert.equal(f.payload().message.content, "Bad prose.");
    f.setDecision({ decision: "pass" });
    for (const hook of sessionHooks) await f.hooks[hook]({ sessionID: "session", system: [] });
  } finally {
    await f.cleanup();
  }
}));
