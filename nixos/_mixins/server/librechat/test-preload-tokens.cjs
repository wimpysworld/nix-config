// The librechat-code-sandbox derivation runs these preload-hook tests during its build.
'use strict';

const assert = require('assert');
const fs = require('fs');
const os = require('os');
const path = require('path');

const preloadPath = process.argv[2];
assert.ok(preloadPath, 'Expected path to preload-tokens.cjs as argv[2]');

// Install the Module._load hooks before loading fixture modules.
require(path.resolve(preloadPath));

const NO_NETWORK_LINE = '- No network access available.';

function writeFile(filePath, content) {
  fs.mkdirSync(path.dirname(filePath), { recursive: true });
  fs.writeFileSync(filePath, content, 'utf8');
}

const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'preload-tokens-test-'));

try {
  const agentsCjsDir = path.join(tmpDir, 'node_modules', '@librechat', 'agents', 'dist', 'cjs');
  const bashExecutorPath = path.join(agentsCjsDir, 'tools', 'BashExecutor.cjs');
  const codeExecutorPath = path.join(agentsCjsDir, 'tools', 'CodeExecutor.cjs');
  const agentsIndexPath = path.join(agentsCjsDir, 'index.cjs');
  const unrelatedIndexPath = path.join(tmpDir, 'other', 'index.cjs');
  const unrelatedBashPath = path.join(tmpDir, 'other', 'tools', 'BashExecutor.cjs');
  const dataProviderPath = path.join(tmpDir, 'packages', 'data-provider', 'index.js');
  const apiPackagePath = path.join(tmpDir, 'packages', 'api', 'index.js');

  writeFile(
    bashExecutorPath,
    `
const desc = 'Run bash commands.\\n- No network access available.\\n- Files in /mnt/data.';
const statefulDesc = 'Run stateful bash.\\n- No network access available.';
class FakeTool {
  constructor(description) {
    this.name = 'execute_bash';
    this.description = description;
  }
  invoke() {
    return 'ok';
  }
}
module.exports = {
  BashExecutionToolDescription: desc,
  StatefulBashExecutionToolDescription: statefulDesc,
  BashExecutionToolDefinition: { name: 'execute_bash', description: desc },
  buildBashExecutionToolDescription(stateful) {
    return stateful ? statefulDesc : desc;
  },
  createBashExecutionTool() {
    return new FakeTool(desc);
  },
};
`,
  );

  writeFile(
    codeExecutorPath,
    `
const desc = 'Run code.\\n- No network access available.\\n- Output returned.';
const statefulDesc = 'Run stateful code.\\n- No network access available.';
module.exports = {
  CodeExecutionToolDescription: desc,
  StatefulCodeExecutionToolDescription: statefulDesc,
  CodeExecutionToolDefinition: { name: 'execute_code', description: desc },
  buildCodeExecutionToolDescription(stateful) {
    return stateful ? statefulDesc : desc;
  },
  createCodeExecutionTool() {
    return { name: 'execute_code', description: desc };
  },
};
`,
  );

  writeFile(
    agentsIndexPath,
    `
module.exports = {
  loadBash: () => require('./tools/BashExecutor.cjs'),
  loadCode: () => require('./tools/CodeExecutor.cjs'),
};
`,
  );

  writeFile(
    unrelatedBashPath,
    `
module.exports = {
  BashExecutionToolDescription: 'Unrelated\\n- No network access available.',
};
`,
  );
  writeFile(unrelatedIndexPath, `module.exports = require('./tools/BashExecutor.cjs');`);

  writeFile(
    dataProviderPath,
    `
module.exports = {
  providerEndpointMap: {},
  parseCompactConvo(params) {
    return params;
  },
};
`,
  );

  writeFile(
    apiPackagePath,
    `
async function loadEphemeralAgent(params) {
  if (params && params.mode === 'null') return null;
  if (params && params.mode === 'undefined') return undefined;
  return {
    id: 'openAI__gpt-6.2-sol',
    provider: 'openAI',
    tools: params && Array.isArray(params.tools) ? params.tools : [],
  };
}
async function loadAgent(params) {
  if (!params || !params.agent_id) return null;
  if (!params.agent_id.startsWith('agent_')) {
    return loadEphemeralAgent(params);
  }
  return {
    id: params.agent_id,
    tools: params.tools || ['execute_code'],
    stateful_code_sessions: params.stateful_code_sessions,
  };
}
module.exports = {
  maxTokensMap: { openAI: {}, agents: {}, custom: {}, azureOpenAI: {} },
};
Object.defineProperty(module.exports, 'loadEphemeralAgent', {
  enumerable: true,
  configurable: false,
  get: () => loadEphemeralAgent,
});
Object.defineProperty(module.exports, 'loadAgent', {
  enumerable: true,
  configurable: false,
  get: () => loadAgent,
});
`,
  );

  // 1. Relative require from /@librechat/agents/dist/cjs/ rewrites BashExecutor and CodeExecutor.
  const agentsIndex = require(agentsIndexPath);
  const bashMod = agentsIndex.loadBash();
  const bashModAgain = agentsIndex.loadBash();
  assert.strictEqual(bashMod, bashModAgain, 'WeakMap cache should return identical wrapper');
  const codeMod = agentsIndex.loadCode();

  const bashTool = bashMod.createBashExecutionTool();
  for (const description of [
    bashMod.BashExecutionToolDescription,
    bashMod.StatefulBashExecutionToolDescription,
    bashMod.BashExecutionToolDefinition.description,
    bashMod.buildBashExecutionToolDescription(false),
    bashMod.buildBashExecutionToolDescription(true),
    bashTool.description,
    codeMod.CodeExecutionToolDescription,
    codeMod.StatefulCodeExecutionToolDescription,
    codeMod.CodeExecutionToolDefinition.description,
    codeMod.buildCodeExecutionToolDescription(false),
    codeMod.buildCodeExecutionToolDescription(true),
    codeMod.createCodeExecutionTool().description,
  ]) {
    assert.ok(!description.includes(NO_NETWORK_LINE), description);
    assert.ok(description.includes('internet access is available'), description);
  }
  assert.strictEqual(bashTool.invoke(), 'ok', 'Prototype methods must remain intact');

  // 2. Direct absolute loads return the same cached wrapped modules.
  assert.strictEqual(require(bashExecutorPath), bashMod);
  assert.strictEqual(require(codeExecutorPath), codeMod);

  // 3. Unrelated modules with the same relative path are untouched.
  const unrelatedMod = require(unrelatedIndexPath);
  assert.ok(unrelatedMod.BashExecutionToolDescription.includes(NO_NETWORK_LINE));

  // 4. Existing hooks (data-provider, @librechat/api) remain intact.
  const dataProvider = require(path.join(tmpDir, 'packages', 'data-provider'));
  const cleaned = dataProvider.parseCompactConvo({
    conversation: { maxContextTokens: 1024, title: 'kept' },
  });
  assert.strictEqual('maxContextTokens' in cleaned.conversation, false);
  assert.strictEqual(cleaned.conversation.title, 'kept');

  const apiPkg = require(path.join(tmpDir, 'packages', 'api'));
  const apiPkgAgain = require(path.join(tmpDir, 'packages', 'api'));
  assert.strictEqual(apiPkg, apiPkgAgain, 'Cached @librechat/api wrapper should be identical');

  // 5. Ephemeral agent hooks enable conversation-scoped stateful_code_sessions when execute_code is present.
  (async () => {
    const withCode = await apiPkg.loadEphemeralAgent({ tools: ['execute_code', 'memory'] });
    assert.strictEqual(withCode.stateful_code_sessions, true);
    assert.strictEqual(withCode.stateful_code_environment, 'conversation');

    const withoutCode = await apiPkg.loadEphemeralAgent({ tools: ['memory'] });
    assert.strictEqual('stateful_code_sessions' in withoutCode, false);
    assert.strictEqual('stateful_code_environment' in withoutCode, false);

    assert.strictEqual(await apiPkg.loadEphemeralAgent({ mode: 'null' }), null);
    assert.strictEqual(await apiPkg.loadEphemeralAgent({ mode: 'undefined' }), undefined);

    // Calling through loadAgent (internal lexical call to loadEphemeralAgent) also sets both fields.
    const viaLoadAgent = await apiPkg.loadAgent({
      agent_id: 'ephemeral',
      tools: ['execute_code'],
    });
    assert.strictEqual(viaLoadAgent.stateful_code_sessions, true);
    assert.strictEqual(viaLoadAgent.stateful_code_environment, 'conversation');

    const viaLoadAgentNoCode = await apiPkg.loadAgent({
      agent_id: 'ephemeral',
      tools: ['memory'],
    });
    assert.strictEqual('stateful_code_sessions' in viaLoadAgentNoCode, false);
    assert.strictEqual('stateful_code_environment' in viaLoadAgentNoCode, false);

    // Persisted agents keep their explicit database setting untouched.
    const persistedDisabled = await apiPkg.loadAgent({
      agent_id: 'agent_custom',
      tools: ['execute_code'],
      stateful_code_sessions: false,
    });
    assert.strictEqual(persistedDisabled.stateful_code_sessions, false);
    assert.strictEqual(persistedDisabled.stateful_code_environment, undefined);
  })().then(
    () => {
      fs.rmSync(tmpDir, { recursive: true, force: true });
    },
    (err) => {
      fs.rmSync(tmpDir, { recursive: true, force: true });
      throw err;
    },
  );
} catch (err) {
  fs.rmSync(tmpDir, { recursive: true, force: true });
  throw err;
}
