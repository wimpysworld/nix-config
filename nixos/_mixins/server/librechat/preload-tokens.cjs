// Preload hook that registers missing model context windows in LibreChat 0.8.8,
// strips any stale 1024-token floor cached in conversation or preset payloads,
// enables conversation-scoped stateful code sessions on ephemeral agents with execute_code,
// and rewrites the code-interpreter tool network-access description to match
// the firewall-filtered internet egress policy.
'use strict';

const Module = require('module');
const originalLoad = Module._load;

let patchedDataProvider = false;
const patchedToolModules = new WeakMap();
const patchedApiModules = new WeakMap();

const NO_NETWORK_LINE = '- No network access available.';
const SANDBOX_ENVIRONMENT_LINES = [
  '- Public internet access is available. Localhost, private LAN, link-local, and Tailscale addresses are blocked by firewall.',
  '- Invoked skill assets and scripts are mounted under /mnt/data/skills/<skillName>/.',
  '- Files in /mnt/data (including extensionless files and dotfiles) persist across calls, while /tmp clears between calls and /var/cache/sandbox holds per-user caches.',
].join('\n');

function enableStatefulCodeSessions(agent) {
  if (
    agent &&
    typeof agent === 'object' &&
    Array.isArray(agent.tools) &&
    agent.tools.includes('execute_code') &&
    agent.stateful_code_sessions === undefined
  ) {
    return {
      ...agent,
      stateful_code_sessions: true,
      stateful_code_environment: agent.stateful_code_environment ?? 'conversation',
    };
  }
  return agent;
}

function wrapMaybeAsyncResult(result, transform) {
  if (result && typeof result.then === 'function') {
    return result.then(transform);
  }
  return transform(result);
}

function isEphemeralAgentId(agentId) {
  return typeof agentId !== 'string' || !agentId.startsWith('agent_');
}

function patchApiModule(exported) {
  if (patchedApiModules.has(exported)) {
    return patchedApiModules.get(exported);
  }

  const extraModels = {
    'gpt-6.1-terra': 1050000,
  };
  for (const bucket of ['openAI', 'agents', 'custom', 'azureOpenAI']) {
    if (exported.maxTokensMap[bucket] && typeof exported.maxTokensMap[bucket] === 'object') {
      Object.assign(exported.maxTokensMap[bucket], extraModels);
    }
  }
  const overrides = Object.create(null);

  if (typeof exported.loadEphemeralAgent === 'function') {
    const originalLoadEphemeralAgent = exported.loadEphemeralAgent;
    overrides.loadEphemeralAgent = function wrappedLoadEphemeralAgent() {
      return wrapMaybeAsyncResult(
        originalLoadEphemeralAgent.apply(this, arguments),
        enableStatefulCodeSessions,
      );
    };
  }

  if (typeof exported.loadAgent === 'function') {
    const originalLoadAgent = exported.loadAgent;
    overrides.loadAgent = function wrappedLoadAgent(params) {
      const result = originalLoadAgent.apply(this, arguments);
      if (params && typeof params === 'object' && isEphemeralAgentId(params.agent_id)) {
        return wrapMaybeAsyncResult(result, enableStatefulCodeSessions);
      }
      return result;
    };
  }

  let needsProxy = false;
  for (const [key, wrappedFn] of Object.entries(overrides)) {
    const desc = Object.getOwnPropertyDescriptor(exported, key);
    if (desc && desc.writable) {
      exported[key] = wrappedFn;
    } else if (desc && desc.configurable) {
      Object.defineProperty(exported, key, {
        value: wrappedFn,
        enumerable: desc.enumerable,
        writable: true,
        configurable: true,
      });
    } else {
      needsProxy = true;
    }
  }

  const result = needsProxy
    ? new Proxy(exported, {
        get(target, prop, receiver) {
          if (typeof prop === 'string' && prop in overrides) {
            return overrides[prop];
          }
          return Reflect.get(target, prop, receiver);
        },
      })
    : exported;

  patchedApiModules.set(exported, result);
  return result;
}

function rewriteNetworkDescription(value) {
  if (typeof value !== 'string') {
    return value;
  }
  return value.replaceAll(NO_NETWORK_LINE, SANDBOX_ENVIRONMENT_LINES);
}

function rewriteToolDescription(tool) {
  if (tool && typeof tool === 'object' && typeof tool.description === 'string') {
    const rewritten = rewriteNetworkDescription(tool.description);
    if (rewritten !== tool.description) {
      try {
        tool.description = rewritten;
      } catch {
        // Leave non-writable tool descriptions untouched.
      }
    }
  }
  return tool;
}

function isExecutorToolModule(request, parent) {
  if (typeof request !== 'string') {
    return false;
  }
  if (
    (request === './tools/BashExecutor.cjs' || request === './tools/CodeExecutor.cjs') &&
    typeof parent?.filename === 'string' &&
    parent.filename.includes('/@librechat/agents/dist/cjs/')
  ) {
    return true;
  }
  return (
    request.endsWith('/@librechat/agents/dist/cjs/tools/BashExecutor.cjs') ||
    request.endsWith('/@librechat/agents/dist/cjs/tools/CodeExecutor.cjs')
  );
}

function wrapExecutorToolModule(exported) {
  if (patchedToolModules.has(exported)) {
    return patchedToolModules.get(exported);
  }
  const wrapped = { ...exported };
  for (const key of [
    'BashExecutionToolDescription',
    'StatefulBashExecutionToolDescription',
    'CodeExecutionToolDescription',
    'StatefulCodeExecutionToolDescription',
  ]) {
    if (typeof exported[key] === 'string') {
      wrapped[key] = rewriteNetworkDescription(exported[key]);
    }
  }
  for (const key of ['BashExecutionToolDefinition', 'CodeExecutionToolDefinition']) {
    const def = exported[key];
    if (def && typeof def === 'object' && typeof def.description === 'string') {
      wrapped[key] = {
        ...def,
        description: rewriteNetworkDescription(def.description),
      };
    }
  }
  for (const key of ['buildBashExecutionToolDescription', 'buildCodeExecutionToolDescription']) {
    if (typeof exported[key] === 'function') {
      const originalBuilder = exported[key];
      wrapped[key] = function wrappedBuildToolDescription() {
        return rewriteNetworkDescription(originalBuilder.apply(this, arguments));
      };
    }
  }
  for (const key of ['createBashExecutionTool', 'createCodeExecutionTool']) {
    if (typeof exported[key] === 'function') {
      const originalFactory = exported[key];
      wrapped[key] = function wrappedCreateExecutionTool() {
        const result = originalFactory.apply(this, arguments);
        if (result && typeof result.then === 'function') {
          return result.then(rewriteToolDescription);
        }
        return rewriteToolDescription(result);
      };
    }
  }
  patchedToolModules.set(exported, wrapped);
  return wrapped;
}

Module._load = function patchedModuleLoad(request, parent, isMain) {
  const exported = originalLoad.apply(this, arguments);

  if (exported && typeof exported === 'object' && isExecutorToolModule(request, parent)) {
    return wrapExecutorToolModule(exported);
  }

  if (
    !patchedDataProvider &&
    (request === 'librechat-data-provider' ||
      (typeof request === 'string' && request.endsWith('/packages/data-provider'))) &&
    exported &&
    typeof exported === 'object'
  ) {
    patchedDataProvider = true;
    if (typeof exported.parseCompactConvo === 'function') {
      const origParseCompactConvo = exported.parseCompactConvo;
      exported.parseCompactConvo = function wrappedParseCompactConvo(params) {
        if (
          params &&
          params.conversation &&
          typeof params.conversation === 'object' &&
          Number(params.conversation.maxContextTokens) <= 1024
        ) {
          const cleanedConversation = { ...params.conversation };
          delete cleanedConversation.maxContextTokens;
          return origParseCompactConvo.call(this, {
            ...params,
            conversation: cleanedConversation,
          });
        }
        return origParseCompactConvo.apply(this, arguments);
      };
    }
  }

  if (
    (request === '@librechat/api' ||
      (typeof request === 'string' && request.endsWith('/packages/api'))) &&
    exported &&
    typeof exported === 'object' &&
    exported.maxTokensMap
  ) {
    return patchApiModule(exported);
  }

  return exported;
};
