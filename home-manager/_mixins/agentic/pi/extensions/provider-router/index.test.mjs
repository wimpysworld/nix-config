import assert from "node:assert/strict";
import {
	mkdtempSync,
	mkdirSync,
	writeFileSync,
	rmSync,
	symlinkSync,
} from "node:fs";
import { homedir, tmpdir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import { after, test } from "node:test";

const packageDir =
	process.env.PI_SUBAGENTS_DIR ??
	join(homedir(), ".pi/agent/npm/node_modules/@tintinweb/pi-subagents");
const { resolveAgentInvocationConfig } = await import(
	pathToFileURL(join(packageDir, "src/invocation-config.ts")).href
);
const { resolveTaskRoute } = await import("./index.ts?resolver");
const { runWorkflow, validateScript, WORKFLOW_AGENT_CAP } = await import(
	pathToFileURL(join(packageDir, "src/workflow/runtime.ts")).href
);
const fixtureHome = mkdtempSync(join(tmpdir(), "provider-router-test-"));
after(() => rmSync(fixtureHome, { recursive: true, force: true }));
const mapDir = join(fixtureHome, ".pi/agent/extensions/provider-router");
mkdirSync(mapDir, { recursive: true });
writeFileSync(
	join(mapDir, "agents.json"),
	JSON.stringify({
		worker: { "openai-codex": "test-model" },
		support: { "openai-codex": "skill-model" },
	}),
);
writeFileSync(
	join(mapDir, "thinking.json"),
	JSON.stringify({
		worker: { "openai-codex": "high" },
		support: { "openai-codex": "low" },
	}),
);
writeFileSync(join(mapDir, "routes.json"), "{malformed stale routes");
const originalHome = process.env.HOME;
let registerProviderRouter;
try {
	process.env.HOME = fixtureHome;
	({ default: registerProviderRouter } = await import("./index.ts"));
} finally {
	if (originalHome === undefined) delete process.env.HOME;
	else process.env.HOME = originalHome;
}

function route(input, provider = "openai-codex", toolName = "Agent") {
	const handlers = new Map();
	registerProviderRouter({
		on: (name, handler) => handlers.set(name, handler),
		events: { on: () => () => {}, emit: () => {} },
	});
	const result = handlers.get("tool_call")(
		{ toolName, input },
		{
			cwd: fixtureHome,
			model: { provider, id: "parent-model" },
			modelRegistry: {
				getAvailable: () =>
					[
						"test-model",
						"command-model",
						"skill-model",
						"explicit-model",
						"parent-model",
					].map((id) => ({ provider: "openai-codex", id })),
			},
		},
	);
	if (result?.block) throw new Error(result.reason);
	return input;
}

const meta =
	'export const meta = {name: "Router test", description: "Test native routes", phases: [{title: "Check"}]};';
async function execute(body, options = {}) {
	const input = route(
		{ script: `${meta}\n${body}`, ...options.input },
		options.provider,
		"SubagentWorkflow",
	);
	assert.equal(validateScript(input.script).meta.name, "Router test");
	const calls = [];
	let running = 0;
	let peak = 0;
	const result = await runWorkflow({
		script: input.script,
		args: { marker: "kept" },
		concurrency: 16,
		signal: AbortSignal.timeout(5000),
		host: {
			spawnAgent: async (request) => {
				calls.push(request);
				peak = Math.max(peak, ++running);
				await new Promise((resolve) => setTimeout(resolve, 5));
				running--;
				return options.fail
					? { ok: false, error: "test failure" }
					: { ok: true, text: request.prompt };
			},
			resumeAgent: async (_id, prompt) => ({ ok: true, text: prompt }),
			abortAgent: () => {},
		},
	});
	return { calls, result, peak, input };
}

test("routes Agent with separate model and thinking fields", () => {
	const result = route({
		subagent_type: "worker",
		description: "Check",
		prompt: "direct",
		inherit_context: false,
		run_in_background: true,
	});
	assert.equal(result.model, "openai-codex/test-model");
	assert.equal(result.thinking, "high");
	assert.equal(result.inherit_context, false);
	assert.equal(result.run_in_background, true);
	assert.equal(result.prompt, "direct");
});

test("preserves explicit, foreground, and inherited-context requests", () => {
	const result = route({
		subagent_type: "worker",
		model: "openai-codex/explicit-model",
		thinking: "low",
		inherit_context: true,
		run_in_background: false,
	});
	assert.equal(result.model, "openai-codex/explicit-model");
	assert.equal(result.thinking, "low");
	assert.equal(result.inherit_context, true);
	assert.equal(result.run_in_background, false);
	assert.equal(
		route({ subagent_type: "worker", model: "explicit-model:medium" }).thinking,
		"medium",
	);
});

test("stale routes are ignored and obsolete native fields pass through unchanged", () => {
	for (const obsolete of [{ command: "review" }, { directSkill: "focused" }]) {
		assert.deepEqual(route({ subagent_type: "worker", ...obsolete }), {
			subagent_type: "worker",
			...obsolete,
			model: "openai-codex/test-model",
			thinking: "high",
		});
		assert.deepEqual(route({ subagent_type: "unmapped", ...obsolete }), {
			subagent_type: "unmapped",
			...obsolete,
		});
		assert.throws(() => route(obsolete), /explicit specialist/);
	}
});

test("explicit model without thinking keeps native thinking fallback", () => {
	assert.deepEqual(route({ subagent_type: "worker", model: "explicit-model" }), {
		subagent_type: "worker",
		model: "openai-codex/explicit-model",
	});
});

test("native invocation config accepts routed and explicit child fields", () => {
	for (const task of [
		{ subagent_type: "worker" },
		{ subagent_type: "worker", model: "explicit-model", thinking: "off" },
	]) {
		const input = route(task);
		const config = resolveAgentInvocationConfig({ extensions: true }, input);
		assert.equal(config.modelInput, input.model);
		assert.equal(config.thinking, input.thinking);
		assert.equal(config.modelFromParams, true);
	}
	const pinned = resolveAgentInvocationConfig(
		{ model: "definition-model", thinking: "high" },
		{ model: "explicit-model", thinking: "low" },
	);
	assert.equal(pinned.modelInput, "definition-model");
	assert.equal(pinned.thinking, "high");
});

test("explicit thinking replaces route thinking before capability validation", () => {
	const state = {
		provider: "openai-codex",
		model: "test-model",
		agents: { worker: { "openai-codex": "test-model" } },
		thinking: { worker: { "openai-codex": "high" } },
		available: ["test-model"],
		supportedThinking: { "test-model": ["off"] },
	};
	assert.equal(
		resolveTaskRoute({ agent: "worker", thinking: "off" }, state),
		"openai-codex/test-model:off",
	);
	assert.throws(
		() => resolveTaskRoute({ agent: "worker" }, state),
		/does not support/,
	);
	assert.equal(
		route({
			subagent_type: "worker",
			model: "explicit-model:high",
			thinking: "off",
		}).thinking,
		"off",
	);
});

test("unmapped agents keep native parent fallback", () => {
	assert.deepEqual(route({ subagent_type: "unmapped" }), {
		subagent_type: "unmapped",
	});
	assert.equal(
		route({ subagent_type: "unmapped", thinking: "low" }).model,
		"openai-codex/parent-model",
	);
});

test("agents without an active provider route keep native fallback", async () => {
	assert.deepEqual(route({ subagent_type: "worker" }, "anthropic"), {
		subagent_type: "worker",
	});
	const { calls, result } = await execute(
		'return await agent("fallback", {agentType: "worker"});',
		{ provider: "anthropic" },
	);
	assert.equal(result.status, "completed", result.error);
	assert.equal(calls.length, 1);
	assert.equal(calls[0].model, undefined);
	assert.equal(calls[0].effort, undefined);
});

test("supporting skill reads and result tools do not select models", () => {
	const read = { path: "/skills/focused/SKILL.md" };
	assert.deepEqual(route({ ...read }, undefined, "read"), read);
	const result = { agent_id: "child" };
	assert.deepEqual(
		route({ ...result }, undefined, "get_subagent_result"),
		result,
	);
	assert.equal(
		route({ subagent_type: "worker", skills: true }).model,
		"openai-codex/test-model",
	);
});

test("unavailable models and unsupported thinking block launches", () => {
	for (const input of [
		{ model: "unavailable-model" },
		{ model: "" },
		{ model: null },
		{ thinking: true },
		{ model: "anthropic/claude-sonnet-5-5" },
		{ thinking: "max" },
	])
		assert.throws(
			() => route({ subagent_type: "worker", ...input }),
			/provider-router:/,
		);
	assert.throws(() => route({ prompt: "missing type" }), /explicit specialist/);
});

test("unsafe worktrees, isolated policy bypasses, and schedules are rejected", () => {
	for (const input of [
		{ isolation: "worktree" },
		{ isolated: true },
		{ extensions: false },
		{ schedule: "+5m" },
	])
		for (const resume of [undefined, "child"])
			assert.throws(
				() => route({ subagent_type: "worker", resume, ...input }),
				/provider-router:/,
			);
});

test("resume retains the existing child contract without route validation", () => {
	for (const overrides of [
		{},
		{ subagent_type: "worker", model: "unavailable-model", thinking: "invalid" },
	]) {
		const input = {
			resume: "child",
			prompt: "Continue",
			run_in_background: true,
			...overrides,
		};
		assert.deepEqual(route({ ...input }), input);
	}
});

test("native parallel workflow queues above twelve and routes every child", async () => {
	const keys = Array.from({ length: 15 }, (_, n) => String(n));
	const { calls, result, peak } = await execute(
		`return await parallel(${JSON.stringify(keys)}.map(key => () => agent(key, {agentType: "worker"})));`,
	);
	assert.equal(result.status, "completed", result.error);
	assert.deepEqual(result.value, keys);
	assert.equal(peak, 12);
	assert.equal(calls.length, keys.length);
	assert.ok(
		calls.every(
			(call) => call.model === "openai-codex/test-model" && call.effort === "high",
		),
	);
});

test("workflow specialists have independent routes and explicit effort wins", async () => {
	const { calls, result } = await execute(`
await agent("primary", {agentType: "worker"});
await agent("support", {agentType: "support"});
return await agent("override", {agentType: "worker", model: "explicit-model:high", effort: "low"});`);
	assert.equal(result.status, "completed", result.error);
	assert.deepEqual(
		calls.map(({ model, effort }) => [model, effort]),
		[
			["openai-codex/test-model", "high"],
			["openai-codex/skill-model", "low"],
			["openai-codex/explicit-model", "low"],
		],
	);
});

test("native workflow rejects off effort before launching a child", async () => {
	const { calls, result } = await execute(
		'return await agent("off", {agentType: "worker", effort: "off"});',
	);
	assert.equal(result.status, "failed");
	assert.match(result.error, /opts.effort must be one of/);
	assert.equal(calls.length, 0);
});

test("native sequential and pipeline workflows preserve values and args", async () => {
	const { calls, result } = await execute(`
const first = await agent(args.marker, {agentType: "worker"});
return await pipeline([first], value => agent(value + "-second", {agentType: "worker", model: "explicit-model", effort: "low"}));`);
	assert.equal(result.status, "completed", result.error);
	assert.deepEqual(result.value, ["kept-second"]);
	assert.equal(calls[1].model, "openai-codex/explicit-model");
	assert.equal(calls[1].effort, "low");
});

test("native workflow validation rejects obsolete routing options", async () => {
	for (const field of ["command", "directSkill"]) {
		const { calls, result } = await execute(
			`return await agent("review", {agentType: "worker", ${field}: "review"});`,
		);
		assert.equal(result.status, "failed");
		assert.match(
			result.error,
			new RegExp(`opts\\.${field} is not a recognised option`),
		);
		assert.equal(calls.length, 0);
	}
});

test("missing agent types and failed required children cannot report success", async () => {
	for (const [body, fail] of [
		['return await agent("missing type");', false],
		['try { await agent("failure", {agentType: "worker"}); } catch {} return "hidden";', true],
		[
			'try { await agent("invalid", {agentType: "worker", model: "unavailable-model"}); } catch {} return "hidden";',
			false,
		],
		['return await parallel([() => {throw new Error("stage");}]);', false],
		['return await pipeline(["a"], () => {throw new Error("stage");});', false],
		[
			'return await agent("unsafe", {agentType: "worker", isolation: "worktree"});',
			false,
		],
		['return await workflow("unrouted");', false],
	]) {
		const { result } = await execute(body, { fail });
		assert.equal(result.status, "failed", body);
	}
});

test("workflows accept more than 64 calls", async () => {
	const { result, calls } = await execute(
		'for (let n = 0; n < 65; n++) await agent(String(n), {agentType: "worker"}); return "done";',
	);
	assert.equal(result.status, "completed", result.error);
	assert.equal(result.value, "done");
	assert.equal(calls.length, 65);
});

test("native 1000-call cap remains even when the script catches errors", async () => {
	assert.equal(WORKFLOW_AGENT_CAP, 1000);
	const { result, calls } = await execute(
		'return await parallel(Array.from({length: 1001}, (_, n) => async () => { try { return await agent(String(n), {agentType: "worker"}); } catch { return "hidden"; } }));',
	);
	assert.equal(result.status, "failed");
	assert.equal(calls.length, 1000);
	assert.match(result.error, /cap of 1000 agents/);
});

test("scriptPath and saved sources receive the same routing wrapper", async () => {
	const root = join(fixtureHome, ".pi/workflows");
	mkdirSync(root, { recursive: true });
	const file = join(root, "fixture.js");
	writeFileSync(
		file,
		`${meta}\nreturn await agent("file", {agentType: "worker"});`,
	);
	const resumeFromRunId = "wf_fixture";
	assert.throws(
		() => route({ resumeFromRunId }, undefined, "SubagentWorkflow"),
		/resumeFromRunId.*scriptPath/,
	);
	for (const source of [{ scriptPath: file }, { script: "", name: "fixture" }]) {
		const { calls, result, input } = await execute(
			"throw new Error('wrong precedence');",
			{ input: { ...source, resumeFromRunId } },
		);
		assert.equal(input.resumeFromRunId, resumeFromRunId);
		assert.equal(input.scriptPath, undefined);
		assert.equal(input.name, undefined);
		assert.equal(result.status, "completed", result.error);
		assert.equal(result.value, "file");
		assert.equal(calls[0].model, "openai-codex/test-model");
	}
	symlinkSync(file, join(root, "linked.js"));
	assert.throws(
		() => route({ name: "linked" }, undefined, "SubagentWorkflow"),
		/not found/,
	);
	assert.throws(
		() => route({ name: "../fixture" }, undefined, "SubagentWorkflow"),
		/safe saved/,
	);
});

test("workflow resume preserves the original specialist contract", async () => {
	const { result, calls } = await execute(`
await agent("first", {agentType: "worker", label: "review"});
return await agent("follow-up", {resume: "review"});`);
	assert.equal(result.status, "completed", result.error);
	assert.equal(result.value, "follow-up");
	assert.equal(calls.length, 1);
});

test("unawaited workflow launches cannot report completion", async () => {
	const { result } = await execute(
		'agent("unobserved", {agentType: "worker"}); return "early";',
	);
	assert.equal(result.status, "failed");
	assert.match(result.error, /unawaited/);
});

test("native workflow cancellation aborts its active mock child", async () => {
	const controller = new AbortController();
	const aborted = [];
	const input = route(
		{ script: `${meta}\nreturn await agent("wait", {agentType: "worker"});` },
		undefined,
		"SubagentWorkflow",
	);
	const result = await runWorkflow({
		script: input.script,
		signal: controller.signal,
		host: {
			spawnAgent: async () => {
				controller.abort();
				return new Promise(() => {});
			},
			abortAgent: (id) => aborted.push(id),
		},
	});
	assert.equal(result.status, "killed");
	assert.equal(aborted.length, 1);
});

test("clean findings complete without verifier launches", async () => {
	const { result, calls } = await execute(`
const findings = [];
return await parallel(findings.map(finding => () => agent(finding, {agentType: "worker"})));`);
	assert.equal(result.status, "completed", result.error);
	assert.deepEqual(result.value, []);
	assert.equal(calls.length, 0);
});

test("workflows with no provider route can return without launching children", async () => {
	const { result } = await execute("return 42;", { provider: "unknown" });
	assert.equal(result.status, "completed", result.error);
	assert.equal(result.value, 42);
});
