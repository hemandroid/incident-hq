/// The setup page: plain HTML, CSS and JS in one string, so there is no build
/// step and the page makes no request outside the local server. Layout: a
/// pipeline strip on top, a step rail on the left, the current step's form in
/// the centre and a collapsible activity log at the bottom.
///
/// This is a plain Dart string: the JS has no dollar signs, and its unicode
/// escapes are written with a doubled backslash.
library;

import 'package:incident_config/incident_config.dart' show aiPresetEndpoints;

import '../product.dart';
import '../setup_answers.dart';

/// One labelled control with helper text; the inline error is added by the
/// page script next to it when a check fails. [control] is ready-made
/// `<input>`/`<select>` markup; its [id] and values are constants or package
/// names (`[a-z0-9_]`), so they are safe inside an attribute. The page script
/// wires `aria-describedby`.
String _group(String id, String label, String help, String control) =>
    '<div class="field"><label for="$id">$label</label>$control'
    '<p class="help" id="$id-help">$help</p></div>';

/// [projectName] is the target folder as a Dart package name; it only ever
/// holds `[a-z0-9_]`, so it is safe inside an attribute.
/// Display names for config keys; the keys stay as option values.
const _presetLabels = {
  'openai': 'OpenAI',
  'groq': 'Groq',
  'anthropic': 'Anthropic',
  'github': 'GitHub Models',
  'ollama': 'Ollama (local, no key)',
  'custom': 'Custom endpoint',
  'none': 'None (skip AI)',
};
const _targetLabels = {'docker': 'Docker', 'render': 'Render'};

String setupPageHtml({String projectName = 'server'}) {
  final presets = aiPresetEndpoints.keys
      .map((k) => '<option value="$k"${k == 'groq' ? ' selected' : ''}>'
          '${_presetLabels[k] ?? k}</option>')
      .join();
  final targets = DeployTarget.values
      .map((t) => '<option value="${t.name}">'
          '${_targetLabels[t.name] ?? t.name}</option>')
      .join();
  return '''<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Set up your $productDisplayName server</title>
<style>
  :root { color-scheme: light dark;
    --primary:#0B57D0; --on-primary:#fff; --primary-container:#D3E3FD; --on-primary-container:#041E49;
    --secondary-container:#C2E7FF; --on-secondary-container:#001D35;
    --success:#146C2E;
    --error:#B3261E; --error-container:#F9DEDC; --on-error-container:#410E0B;
    --bg:#F8FAFD; --surface:#fff; --surface-container:#F0F4F9; --surface-high:#E9EEF6;
    --outline:#747775; --outline-variant:#C4C7C5; --on-surface:#1F1F1F; --on-surface-variant:#444746;
    --sans:system-ui, -apple-system, "Segoe UI", Roboto, sans-serif;
    --mono:ui-monospace, "SFMono-Regular", Menlo, Consolas, monospace; }
  @media (prefers-color-scheme: dark) { :root {
    --primary:#A8C7FA; --on-primary:#062E6F; --primary-container:#0842A0; --on-primary-container:#D3E3FD;
    --secondary-container:#004A77; --on-secondary-container:#C2E7FF;
    --success:#6DD58C;
    --error:#F2B8B5; --error-container:#8C1D18; --on-error-container:#F9DEDC;
    --bg:#0E0E0F; --surface:#131314; --surface-container:#1E1F20; --surface-high:#282A2C;
    --outline:#8E918F; --outline-variant:#444746; --on-surface:#E3E3E3; --on-surface-variant:#C4C7C5; } }
  * { box-sizing:border-box; }
  body { margin:0; background:var(--bg); color:var(--on-surface); font:400 15px/22px var(--sans); }
  :focus-visible { outline:2px solid var(--primary); outline-offset:2px; }
  main { max-width:1040px; margin:0 auto; padding:24px 16px 48px; display:grid; gap:16px; }
  h1 { font:400 24px/32px var(--sans); margin:0; }
  h2 { font:500 18px/24px var(--sans); margin:0; }
  h3 { font:500 14px/20px var(--sans); margin:0; }
  p { margin:0; }
  svg { width:24px; height:24px; flex:none; fill:none; stroke:currentColor; stroke-width:1.8; stroke-linecap:round; stroke-linejoin:round; }

  /* Pipeline strip: a slim row of five nodes; it grows on the test step. */
  #pipeline { position:relative; display:grid; grid-template-columns:repeat(5, minmax(0,1fr)); gap:8px; padding:12px; border-radius:20px; background:var(--surface-container); overflow:hidden; }
  .node { position:relative; z-index:1; display:flex; flex-direction:column; align-items:center; gap:4px; min-width:0; text-align:center; color:var(--on-surface-variant); }
  .node .ico { width:40px; height:40px; border-radius:12px; border:1.5px dashed var(--outline); display:grid; place-items:center; background:var(--surface); transition:background .3s, color .3s; }
  .node.lit { color:var(--on-surface); }
  /* Node states: waiting (dashed), current (ring), done (filled + check), failed (error + "!"). */
  .node .ico { position:relative; transition:background .3s, color .3s, box-shadow .3s; }
  .node.now .ico { border:1.5px solid var(--primary); color:var(--primary); background:var(--surface); box-shadow:0 0 0 4px var(--primary-container); animation:ring 1.6s ease-out infinite; }
  @keyframes ring { 0% { box-shadow:0 0 0 0 var(--primary-container); } 70% { box-shadow:0 0 0 8px transparent; } 100% { box-shadow:0 0 0 0 transparent; } }
  .node.lit .ico { border:0; background:var(--primary); color:var(--on-primary); animation:none; box-shadow:none; }
  .node.bad .ico { border:0; background:var(--error-container); color:var(--on-error-container); animation:none; box-shadow:none; }
  .node.lit .ico::after, .node.bad .ico::after { content:""; position:absolute; top:-5px; right:-5px; width:16px; height:16px; border-radius:50%; border:2px solid var(--surface-container); }
  .node.lit .ico::after { background:#146C2E url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16'%3E%3Cpath d='M4 8.5l2.5 2.5L12 5.5' fill='none' stroke='white' stroke-width='2' stroke-linecap='round' stroke-linejoin='round'/%3E%3C/svg%3E") center/12px no-repeat; }
  .node.bad .ico::after { background:#B3261E url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16'%3E%3Cpath d='M8 4v5M8 11.5v.5' fill='none' stroke='white' stroke-width='2' stroke-linecap='round'/%3E%3C/svg%3E") center/12px no-repeat; }
  .node b { font:500 13px/18px var(--sans); }
  .node small { display:none; font:12px/16px var(--sans); }
  .wire { position:absolute; left:10%; right:10%; top:32px; height:2px; background:var(--outline-variant); }
  .wire i { position:absolute; inset:0 auto 0 0; width:0; background:var(--primary); transition:width .5s; }
  .packet { position:absolute; top:26px; left:10%; width:14px; height:14px; margin-left:-7px; border-radius:50%; background:var(--primary); box-shadow:0 0 0 4px var(--primary-container); opacity:0; }
  #pipeline.sending .packet { opacity:1; animation:fly 2s ease-in-out infinite; }
  @keyframes fly { to { left:90%; } }
  #pipeline.expanded { padding:24px 12px; }
  #pipeline.expanded .node { flex-direction:column; text-align:center; }
  #pipeline.expanded .node .ico { width:56px; height:56px; border-radius:16px; }
  #pipeline.expanded .node small { display:block; }
  #pipeline.expanded .wire { top:51px; }
  #pipeline.expanded .packet { top:45px; }

  /* Console: rail, form, activity log. */
  .console { display:grid; grid-template-columns:220px minmax(0,1fr); background:var(--surface); border:1px solid var(--outline-variant); border-radius:28px; overflow:hidden; }
  #stepper { list-style:none; margin:0; padding:16px 12px; display:grid; align-content:start; gap:2px; background:var(--surface-container); }
  #stepper li { position:relative; display:flex; align-items:center; gap:12px; min-height:48px; padding:0 16px; border-radius:999px; color:var(--on-surface-variant); font-weight:500; }
  #stepper li.current { background:var(--secondary-container); color:var(--on-secondary-container); }
  .dot { width:24px; height:24px; flex:none; border-radius:50%; border:1.5px solid var(--outline); display:grid; place-items:center; font-size:12px; line-height:1; }
  .done .dot { background:var(--success); border-color:var(--success); color:var(--surface); }
  .fail .dot { background:var(--error); border-color:var(--error); color:var(--surface); }
  .pane { padding:24px 28px; display:grid; gap:20px; align-content:start; min-width:0; }
  section { display:none; gap:16px; }
  section.current { display:grid; }
  .grid { display:grid; grid-template-columns:repeat(auto-fit, minmax(min(100%, 220px), 1fr)); gap:16px 20px; }
  .field { display:grid; gap:6px; min-width:0; align-content:start; }
  label { font-weight:500; }
  .help { color:var(--on-surface-variant); font-size:12px; line-height:16px; }
  .err { color:var(--error); font-size:13px; line-height:18px; }
  input, select { width:100%; min-height:48px; padding:11px 15px; font:16px/24px var(--sans); color:var(--on-surface); background:var(--surface); border:1px solid var(--outline); border-radius:4px; }
  input:hover, select:hover { border-color:var(--on-surface); }
  input:focus, select:focus { outline:none; border-color:var(--primary); box-shadow:inset 0 0 0 1px var(--primary); }
  input[aria-invalid="true"] { border-color:var(--error); box-shadow:inset 0 0 0 1px var(--error); }
  button { min-height:48px; padding:0 24px; font:500 14px/20px var(--sans); border:0; border-radius:999px; background:var(--primary); color:var(--on-primary); cursor:pointer; }
  button.secondary { background:transparent; color:var(--primary); border:1px solid var(--outline); }
  button:disabled { background:var(--surface-high); color:var(--on-surface-variant); border-color:transparent; cursor:not-allowed; }
  button:hover:not(:disabled) { filter:brightness(1.08); }
  .row { display:flex; gap:12px; flex-wrap:wrap; align-items:center; }
  .result { min-height:22px; overflow-wrap:anywhere; white-space:pre-wrap; }
  .result.ok { color:var(--success); }
  .result.fail { color:var(--error); }
  pre { margin:0; padding:12px 16px; overflow-x:auto; background:var(--surface-container); border-radius:12px; font:13px/20px var(--mono); }
  nav { display:flex; justify-content:flex-end; gap:12px; }
  #back { margin-right:auto; }
  #cards { display:grid; grid-template-columns:repeat(auto-fit, minmax(min(100%, 240px), 1fr)); gap:12px; }
  #cards[hidden] { display:none; }
  .card { border:1px solid var(--outline-variant); border-radius:16px; padding:16px; display:grid; gap:6px; min-width:0; overflow-wrap:anywhere; }
  .card a { color:var(--primary); }

  #files-list summary { min-height:40px; padding:0; color:var(--primary); }
  #files-list pre { margin-top:8px; }
  #activity { margin:0 28px 24px; background:var(--surface-container); border-radius:16px; overflow:hidden; }
  summary { display:flex; align-items:center; justify-content:space-between; min-height:48px; padding:0 16px; cursor:pointer; font-weight:500; }
  #log { margin:0; height:156px; overflow-y:auto; border-radius:0; background:transparent; white-space:pre-wrap; overflow-wrap:anywhere; color:var(--on-surface-variant); }
  #log .ok { color:var(--success); }
  #log .bad { color:var(--error); }
  #log em { font-style:normal; font-weight:700; }

  @media (max-width:720px) {
    .console { grid-template-columns:minmax(0,1fr); }
    #stepper { grid-auto-flow:column; grid-auto-columns:max-content; padding:8px; overflow-x:auto; }
    #stepper li { padding:0 8px; }
    #stepper li:not(.current) span:last-child { position:absolute; width:1px; height:1px; overflow:hidden; clip-path:inset(50%); white-space:nowrap; }
    .pane { padding:20px 16px; }
    #activity { margin:0 16px 16px; }
  }
  @media (max-width:600px) {
    .node b, #pipeline.expanded .node small { position:absolute; width:1px; height:1px; overflow:hidden; clip-path:inset(50%); }
    .node .ico { width:44px; height:44px; }
    .wire { top:34px; }
    .packet { top:28px; }
    #pipeline.expanded .node .ico { width:44px; height:44px; }
    #pipeline.expanded { padding:12px; }
    #pipeline.expanded .wire { top:34px; }
    #pipeline.expanded .packet { top:28px; }
  }
  .field[hidden] { display:none; }
  h2:focus { outline:none; }
  @media (prefers-reduced-motion: reduce) { *, *::before, *::after { transition:none !important; animation:none !important; } }
</style>
</head>
<body>
<main>
<h1>Set up your $productDisplayName server</h1>

<div id="pipeline" role="group" aria-label="Crash pipeline">
  <div class="wire"><i></i></div><div class="packet"></div>
  <div class="node" title="Your app"><span class="ico"><svg viewBox="0 0 24 24"><rect x="7" y="2" width="10" height="20" rx="2"/><path d="M11 18h2"/></svg></span><b>Your app</b><small>sends the crash</small></div>
  <div class="node" title="Server"><span class="ico"><svg viewBox="0 0 24 24"><rect x="3" y="4" width="18" height="6" rx="1.5"/><rect x="3" y="14" width="18" height="6" rx="1.5"/><path d="M7 7h.01M7 17h.01"/></svg></span><b>Server</b><small>receives it</small></div>
  <div class="node" title="AI model"><span class="ico"><svg viewBox="0 0 24 24"><path d="M12 3l1.9 5.1L19 10l-5.1 1.9L12 17l-1.9-5.1L5 10l5.1-1.9z"/></svg></span><b>AI model</b><small>finds the cause</small></div>
  <div class="node" title="Jira"><span class="ico"><svg viewBox="0 0 24 24"><rect x="4" y="4" width="16" height="16" rx="2"/><path d="M8 12l3 3 5-6"/></svg></span><b>Jira</b><small>files the ticket</small></div>
  <div class="node" title="Slack"><span class="ico"><svg viewBox="0 0 24 24"><path d="M4 4h16v12H8l-4 4z"/></svg></span><b>Slack</b><small>alerts the team</small></div>
</div>

<div class="console">
<ol id="stepper" aria-label="Setup steps">
  <li><span class="dot">1</span><span>Project</span></li>
  <li><span class="dot">2</span><span>AI model</span></li>
  <li><span class="dot">3</span><span>Jira</span></li>
  <li><span class="dot">4</span><span>Slack</span></li>
  <li><span class="dot">5</span><span>Deploy</span></li>
  <li><span class="dot">6</span><span>Test</span></li>
</ol>

<div>
<div class="pane">
<section>
  <h2>Project</h2>
  <div class="grid">
    ${_group('project-name', 'Project name', 'A Dart package name: lowercase letters, digits and underscores.', '<input id="project-name" value="$projectName" autocomplete="off">')}
    ${_group('base-path', 'Base path', 'Leave empty to serve at the root.', '<input id="base-path" autocomplete="off">')}
    ${_group('ingest-path', 'Ingest path', 'Where your app sends crashes.', '<input id="ingest-path" value="${SetupAnswers.defaultIngestPath}" autocomplete="off">')}
    ${_group('port', 'Port', 'The server listens here.', '<input id="port" value="${SetupAnswers.defaultPort}" inputmode="numeric" autocomplete="off">')}
  </div>
</section>

<section>
  <h2>AI model</h2>
  <div class="grid">
    ${_group('ai-preset', 'AI provider', 'Any chat-completions provider works.', '<select id="ai-preset">$presets</select>')}
    ${_group('ai-model', 'Model', 'For example llama-3.3-70b.', '<input id="ai-model" autocomplete="off">')}
    ${_group('ai-key', 'API key', 'Stays on this machine; written to the server .env.', '<input id="ai-key" type="password" autocomplete="off">')}
    ${_group('ai-endpoint', 'Endpoint URL', 'The chat-completions URL of your provider.', '<input id="ai-endpoint" autocomplete="off">')}
  </div>
  <div class="row"><button id="test-ai" type="button">Test AI model</button></div>
  <div id="ai-result" class="result" role="status"></div>
</section>

<section>
  <h2>Jira</h2>
  <div class="grid">
    ${_group('jira-site', 'Jira site', 'For example acme.atlassian.net.', '<input id="jira-site" autocomplete="off">')}
    ${_group('jira-email', 'Account email', 'The Atlassian account that owns the token.', '<input id="jira-email" autocomplete="off">')}
    ${_group('jira-token', 'API token', 'Create one in your Atlassian account settings.', '<input id="jira-token" type="password" autocomplete="off">')}
    ${_group('jira-project', 'Project key', 'The tickets go into this project.', '<input id="jira-project" autocomplete="off">')}
    ${_group('jira-issue-type', 'Issue type', 'Must exist in that project.', '<input id="jira-issue-type" value="${SetupAnswers.defaultJiraIssueType}" autocomplete="off">')}
    ${_group('jira-assignee', 'Assignee account ID (optional)', 'Leave empty to keep tickets unassigned.', '<input id="jira-assignee" autocomplete="off">')}
  </div>
  <div class="row"><button id="test-jira" type="button">Test Jira</button></div>
  <div id="jira-result" class="result" role="status"></div>
</section>

<section>
  <h2>Slack</h2>
  <div class="grid">
    ${_group('slack-token', 'Bot token', 'Starts with xoxb-.', '<input id="slack-token" type="password" autocomplete="off">')}
    ${_group('slack-channel', 'Channel ID', 'The bot must be a member of the channel.', '<input id="slack-channel" autocomplete="off">')}
  </div>
  <div class="row"><button id="test-slack" type="button">Test Slack</button></div>
  <div id="slack-result" class="result" role="status"></div>
</section>

<section>
  <h2>Deploy</h2>
  ${_group('deploy-target', 'Deploy target', 'Decides which files are generated next to the server.', '<select id="deploy-target">$targets</select>')}
  <div class="row"><button id="generate" type="button">Generate project</button></div>
  <div id="generate-result" class="result" role="status"></div>
  <details id="files-list" hidden><summary>Show files</summary><pre id="files"></pre></details>
  <pre id="app-snippet" hidden></pre>
  <div class="row"><button id="copy-snippet" class="secondary" type="button" hidden>Copy</button></div>
</section>

<section>
  <h2>Test</h2>
  <p>Send a sample crash through your new project's own settings.</p>
  <div class="row">
    <button id="test-crash" type="button">Send test crash</button>
    <button id="finish" type="button">Finish</button>
  </div>
  <div id="test-crash-result" class="result" role="status"></div>
  <div id="cards" hidden>
    <div class="card"><h3>Jira ticket</h3><p id="ticket-card"></p></div>
    <div class="card"><h3>Slack alert</h3><p id="slack-card"></p></div>
  </div>
</section>

<nav>
  <button id="back" class="secondary" type="button">Back</button>
  <button id="next" type="button">Next</button>
</nav>
</div>

<details id="activity">
  <summary>Activity log</summary>
  <pre id="log" tabindex="0"></pre>
</details>
</div>
</div>
</main>
<script>
"use strict";
const token = new URLSearchParams(location.search).get("t") || "";
const byId = (id) => document.getElementById(id);
const sections = [...document.querySelectorAll("section")];
for (const s of sections) s.querySelector("h2").tabIndex = -1;
// Show only the AI fields the chosen provider needs, as the terminal does.
function syncAi() {
  const p = byId("ai-preset").value;
  byId("ai-endpoint").closest(".field").hidden = p !== "custom";
  byId("ai-model").closest(".field").hidden = p === "none";
  byId("ai-key").closest(".field").hidden = p === "none" || p === "ollama";
}
byId("ai-preset").addEventListener("change", syncAi);
syncAi();
const dots = [...document.querySelectorAll("#stepper li")];
const nodes = [...document.querySelectorAll("#pipeline .node")];
// Steps with a live check keep Next disabled until it passes; any edit resets.
const checkedSteps = [1, 2, 3];
const passed = new Set();
const failed = new Set();
// Per step, bumped on every edit to it: a check in flight during the edit
// cannot pass (or fail) the step for the old values, and editing one step
// never cancels another step's check.
const epochs = [0, 0, 0, 0, 0, 0];
// crash is null until a test crash ran, then true (delivered) or false (failed).
let step = 0, cloudId = "", generated = false, finished = false, crash = null, sending = false;

const fields = {
  projectName: "project-name", basePath: "base-path", ingestPath: "ingest-path", port: "port",
  aiPreset: "ai-preset", aiModel: "ai-model", aiApiKey: "ai-key", aiEndpoint: "ai-endpoint",
  jiraSite: "jira-site", jiraEmail: "jira-email", jiraApiToken: "jira-token",
  jiraProjectKey: "jira-project", jiraIssueType: "jira-issue-type", jiraAssigneeAccountId: "jira-assignee",
  slackBotToken: "slack-token", slackChannelId: "slack-channel", deployTarget: "deploy-target",
};

// Empty fields are left out: the server treats a missing answer as not given.
function answers() {
  const a = {};
  for (const [key, id] of Object.entries(fields)) a[key] = byId(id).value.trim();
  if (a.aiPreset === "none") a.aiModel = "";
  if (a.aiPreset === "none" || a.aiPreset === "ollama") a.aiApiKey = "";
  if (a.aiPreset !== "custom") a.aiEndpoint = "";
  if (cloudId) a.jiraCloudId = cloudId;
  for (const k of Object.keys(a)) if (a[k] === "") delete a[k];
  return a;
}

// Never rejects: a dropped connection reads as a failed answer, so every
// caller re-enables its button and shows the error instead of sticking.
async function call(path, body) {
  try {
    const r = await fetch(path, {
      method: "POST",
      headers: {"X-Setup-Token": token, "Content-Type": "application/json"},
      body: JSON.stringify(body || {}),
    });
    return {status: r.status, json: await r.json().catch(() => ({}))};
  } catch {
    return {status: 0, json: {error: "Can't reach the setup command. Run $productName create --ui again, then reload this page."}};
  }
}

// Activity log. A line equal to the one before it only raises that line's
// count; a failure opens the panel so it is not missed.
let lastLine = null;
function log(text, kind) {
  const box = byId("log");
  if (lastLine && lastLine.text === text && lastLine.kind === kind) {
    lastLine.count++;
    lastLine.el.querySelector("em").textContent = " \\u00d7" + lastLine.count;
  } else {
    const el = document.createElement("div");
    if (kind) el.className = kind;
    el.append(document.createTextNode(text), document.createElement("em"));
    box.append(el);
    lastLine = {text, kind, el, count: 1};
  }
  if (kind === "bad") byId("activity").open = true;
  box.scrollTop = box.scrollHeight;
}

// Only check results are coloured in the log; [logKind] "" keeps any other
// outcome (generate, finish) neutral.
function show(id, ok, text, logKind = ok ? "ok" : "bad") {
  const el = byId(id);
  el.className = "result " + (ok ? "ok" : "fail");
  el.textContent = (ok ? "\\u2713 " : "\\u2717 ") + text;
  log(text, logKind);
}

function clearResult(id, text = "") {
  byId(id).className = "result";
  byId(id).textContent = text;
}

// Inline errors sit under the field; aria-invalid also draws the red outline.
function setError(input, message) {
  const id = input.id + "-err";
  let err = byId(id);
  if (!message) {
    input.removeAttribute("aria-invalid");
    input.setAttribute("aria-describedby", input.id + "-help");
    if (err) err.remove();
    return;
  }
  if (!err) {
    err = document.createElement("p");
    err.id = id;
    err.className = "err";
    input.parentNode.append(err);
  }
  err.textContent = message;
  input.setAttribute("aria-invalid", "true");
  input.setAttribute("aria-describedby", id + " " + input.id + "-help");
}

// Ids that must be filled before a step's live check can run.
function missing(stepIndex) {
  const preset = byId("ai-preset").value;
  const need = {
    0: ["project-name", "ingest-path", "port"],
    1: [preset === "none" ? "" : "ai-model", preset === "none" || preset === "ollama" ? "" : "ai-key",
        preset === "custom" ? "ai-endpoint" : ""],
    2: ["jira-site", "jira-email", "jira-token", "jira-project", "jira-issue-type"],
    3: ["slack-token", "slack-channel"],
  }[stepIndex] || [];
  const bad = [];
  for (const id of need) {
    if (!id) continue;
    const input = byId(id);
    const label = document.querySelector('label[for="' + id + '"]').textContent;
    const port = Number(input.value);
    const msg = !input.value.trim() ? label + " is required."
      : id === "port" && !(Number.isInteger(port) && port > 0 && port < 65536) ? "Port must be 1 to 65535."
      : "";
    setError(input, msg);
    if (msg) bad.push({input, msg});
  }
  if (bad.length) {
    bad[0].input.focus();
    // Validation is not a check result: neutral line, but still surface the panel.
    log(bad.map((b) => b.msg).join(" "));
    byId("activity").open = true;
  }
  return bad.length > 0;
}

function lightPipeline() {
  // The app node lights only once a test crash got through, as in the terminal.
  const lit = [false, generated, passed.has(1), passed.has(2), passed.has(3)];
  // The node for the current step: AI, Jira, Slack, the server (deploy), the app (test).
  const current = {1: 2, 2: 3, 3: 4, 4: 1, 5: 0}[step];
  nodes.forEach((n, i) => {
    const isLit = crash === true || lit[i];
    const isBad = !isLit && ((crash === false && i === 1) || (i === current && failed.has(step)));
    n.classList.toggle("lit", isLit);
    n.classList.toggle("bad", isBad);
    n.classList.toggle("now", !isLit && !isBad && i === current && !finished);
    const state = isLit ? "done" : isBad ? "failed" : i === current ? "in progress" : "waiting";
    n.setAttribute("aria-label", n.querySelector("b").textContent + ": " + state);
  });
  // The wire shows how far a crash has travelled: from the app up to the first
  // node that is not lit yet, so it never runs through unlit nodes.
  const on = nodes.map((n) => n.classList.contains("lit"));
  const reach = on.indexOf(false) === -1 ? 5 : on.indexOf(false);
  document.querySelector(".wire i").style.width = Math.max(0, reach - 1) * 25 + "%";
  byId("pipeline").classList.toggle("expanded", step === 5);
}

// Focus moves to the new step's heading so screen readers and keyboard users
// start there instead of at the top of the page.
let shownStep = step;
function render() {
  sections.forEach((s, i) => s.classList.toggle("current", i === step));
  // Focus only after the section is shown: a hidden heading cannot take focus.
  if (step !== shownStep) {
    shownStep = step;
    sections[step].querySelector("h2").focus();
  }
  dots.forEach((d, i) => {
    d.classList.toggle("current", i === step);
    d.classList.toggle("done", passed.has(i) || (i === 0 && step > 0) || (i === 4 && generated) || (i === 5 && finished));
    d.classList.toggle("fail", failed.has(i));
    d.setAttribute("aria-current", i === step ? "step" : "false");
    d.querySelector(".dot").textContent = failed.has(i) ? "\\u2717" : d.classList.contains("done") ? "\\u2713" : String(i + 1);
  });
  // No Back on the first step: a disabled one still reads as an action.
  byId("back").hidden = step === 0;
  byId("back").disabled = finished;
  byId("next").hidden = step === 5;
  byId("next").disabled = finished ||
    (checkedSteps.includes(step) && !passed.has(step)) || (step === 4 && !generated);
  // The primary action moves from sending to finishing once a crash went through.
  byId("test-crash").classList.toggle("secondary", crash === true);
  byId("test-crash").disabled = finished || sending;
  byId("finish").disabled = crash !== true || finished;
  lightPipeline();
}

async function runCheck(kind, resultId, stepIndex) {
  if (missing(stepIndex)) return;
  // One check at a time per step: a second click would race the first.
  const button = byId("test-" + kind);
  button.disabled = true;
  clearResult(resultId, "Checking\\u2026");
  log("Checking " + kind + "\\u2026");
  const e = epochs[stepIndex];
  const {json} = await call("/api/check/" + kind, answers());
  button.disabled = false;
  if (e !== epochs[stepIndex]) {
    clearResult(resultId);
    log("Check cancelled");
    return;
  }
  const ok = json.ok === true;
  const message = json.message || json.error || "The setup command sent no result. Run the check again.";
  // A failure reads as what happened, then how to fix it.
  show(resultId, ok, ok || !json.fix ? message : message + " " + json.fix);
  failed.delete(stepIndex);
  if (ok) {
    passed.add(stepIndex);
    if (kind === "jira") cloudId = (json.data && json.data.cloudId) || "";
  } else {
    if (kind === "jira") cloudId = "";
    failed.add(stepIndex);
  }
  render();
}

// Any edit on the form steps makes the generated project stale: drop it, the
// test crash that ran against it, and only the edited step's check.
for (let i = 0; i < 5; i++) {
  sections[i].addEventListener("input", () => {
    epochs[i]++;
    // The cloud id belongs to the old site; drop it so /api/generate cannot send it.
    if (i === 2) cloudId = "";
    passed.delete(i);
    failed.delete(i);
    // The step's own check result is stale; generate-result is cleared below.
    const result = sections[i].querySelector(".result");
    if (result) clearResult(result.id);
    clearResult("generate-result");
    generated = false;
    crash = null;
    failed.delete(4);
    failed.delete(5);
    byId("cards").hidden = true;
    clearResult("test-crash-result");
    byId("generate").disabled = false;
    byId("app-snippet").hidden = byId("copy-snippet").hidden = byId("files-list").hidden = true;
    render();
  });
}
for (const input of document.querySelectorAll("input, select")) {
  setError(input, "");
  input.addEventListener("input", () => setError(input, ""));
}
byId("test-ai").onclick = () => runCheck("ai", "ai-result", 1);
byId("test-jira").onclick = () => runCheck("jira", "jira-result", 2);
byId("test-slack").onclick = () => runCheck("slack", "slack-result", 3);

// Generate and the test crash depend on every step, so any edit while they are
// in flight makes their answer stale.
const stamp = () => epochs.join();

byId("generate").onclick = async () => {
  // A second click while the request is out would write the project twice.
  byId("generate").disabled = true;
  log("Generating project\\u2026");
  const e = stamp();
  const {status, json} = await call("/api/generate", answers());
  if (e !== stamp()) {
    byId("generate").disabled = false;
    return log("Generate cancelled");
  }
  if (status !== 200) {
    byId("generate").disabled = false;
    failed.add(4);
    render();
    return show("generate-result", false, json.error || "Couldn't generate the project. Check the earlier steps, then select Generate project again.", "");
  }
  failed.delete(4);
  generated = true;
  show("generate-result", true, "Created " + json.files.length + " files in " + json.dir + "/.", "");
  // The file list stays closed: announcing every name drowns the result.
  byId("files").textContent = json.files.join("\\n");
  byId("files-list").open = false;
  byId("files-list").hidden = false;
  byId("app-snippet").textContent = json.snippet;
  byId("app-snippet").hidden = false;
  byId("copy-snippet").hidden = false;
  render();
};
byId("copy-snippet").onclick = () => navigator.clipboard.writeText(byId("app-snippet").textContent);

byId("test-crash").onclick = async () => {
  const pipeline = byId("pipeline");
  crash = null;
  // A second click while the request is out would send a second real crash.
  sending = true;
  render();
  byId("cards").hidden = true;
  clearResult("test-crash-result", "Sending\\u2026");
  log("Sending test crash\\u2026");
  pipeline.classList.add("sending");
  const e = stamp();
  const {status, json} = await call("/api/test-crash");
  pipeline.classList.remove("sending");
  sending = false;
  if (e !== stamp()) {
    clearResult("test-crash-result");
    log("Check cancelled");
    return render();
  }
  crash = status === 200 && json.ok === true;
  failed.delete(5);
  if (!crash) failed.add(5);
  show("test-crash-result", crash, json.message || json.error || "The test crash sent no result. Select Send test crash again.");
  if (crash) {
    const url = String(json.ticketUrl || "");
    const ticket = byId("ticket-card");
    ticket.textContent = json.isRepeat ? "Matched an existing ticket. " : "Ticket created. ";
    // Only an https link is made clickable; the text comes from the server's check.
    if (url.startsWith("https://")) {
      const a = document.createElement("a");
      a.href = url;
      a.target = "_blank";
      a.rel = "noopener noreferrer";
      a.textContent = url;
      ticket.append(a);
    }
    byId("slack-card").textContent = "Alert sent to " + (byId("slack-channel").value.trim() || "your channel") + ".";
    byId("cards").hidden = false;
  }
  render();
};
byId("finish").onclick = async () => {
  byId("finish").disabled = true;
  const {status, json} = await call("/api/finish");
  if (status !== 200) {
    byId("finish").disabled = false;
    return show("test-crash-result", false,
      json.error || "Couldn't finish setup. Select Finish to try again.", "");
  }
  finished = true;
  show("test-crash-result", true, "Done. You can close this tab.", "");
  render();
};
byId("next").onclick = () => { if (!missing(step)) { step = Math.min(5, step + 1); render(); } };
byId("back").onclick = () => {
  step = Math.max(0, step - 1);
  // Later steps run again on the way forward, so their failures no longer apply.
  if (failed.delete(4)) clearResult("generate-result");
  if (failed.delete(5)) clearResult("test-crash-result");
  for (const f of [...failed]) if (f > step) failed.delete(f);
  render();
};
render();
</script>
</body>
</html>
''';
}
