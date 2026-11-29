import { test, expect } from '@playwright/test';
import { spawn } from 'node:child_process';
import { existsSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const cliDir = fileURLToPath(new URL('..', import.meta.url));

// Resolves with the value of the first `<key>=` line the process prints.
function readLines(child, keys) {
  return new Promise((resolve, reject) => {
    const found = {};
    let buffered = '';
    child.stdout.on('data', (chunk) => {
      buffered += chunk;
      const lines = buffered.split('\n');
      buffered = lines.pop();
      for (const line of lines) {
        for (const key of keys) {
          if (line.startsWith(`${key}=`)) found[key] = line.slice(key.length + 1).trim();
        }
      }
      if (keys.every((k) => k in found)) resolve(found);
    });
    child.once('exit', (code) =>
      reject(new Error(`server exited early with code ${code}`)));
  });
}

function startServer() {
  const server = spawn('dart', ['run', 'test_e2e/serve_fake_gui.dart'], {
    cwd: cliDir,
    stdio: ['ignore', 'pipe', 'inherit'],
  });
  const exited = new Promise((resolve) => server.once('exit', resolve));
  return { server, exited, ready: readLines(server, ['URL', 'TARGET']) };
}

// Fills and checks the AI, Jira and Slack steps from step 2, leaving the page on step 5.
async function fillThroughSlack(page) {
  await page.selectOption('#ai-preset', 'groq');
  await page.fill('#ai-model', 'fake-model');
  await page.fill('#ai-key', 'fake-ai-key');
  await page.click('#test-ai');
  await expect(page.locator('#ai-result')).toContainText('\u2713');
  await page.click('#next');

  await page.fill('#jira-site', 'example.atlassian.net');
  await page.fill('#jira-email', 'dev@example.com');
  await page.fill('#jira-token', 'fake-token');
  await page.fill('#jira-project', 'DEMO');
  await page.click('#test-jira');
  await expect(page.locator('#jira-result')).toContainText('\u2713');
  await page.click('#next');

  await page.fill('#slack-token', 'fake-slack-token');
  await page.fill('#slack-channel', 'C0FAKE');
  await page.click('#test-slack');
  await expect(page.locator('#slack-result')).toContainText('\u2713');
  await page.click('#next');
}

test('empty fields show inline errors; repeated log lines collapse', async ({ page }) => {
  const { server, ready } = startServer();
  try {
    await page.setViewportSize({ width: 375, height: 800 });
    await page.goto((await ready).URL);
    await page.fill('#project-name', '');
    await page.click('#next');
    await expect(page.locator('#project-name')).toHaveAttribute('aria-invalid', 'true');
    await expect(page.locator('#project-name-err')).toContainText('required');
    await expect(page.locator('#activity')).toHaveJSProperty('open', true);
    await page.click('#next');
    await expect(page.locator('#log div')).toHaveCount(1);
    await expect(page.locator('#log em')).toHaveText('\u00d72');
    await page.fill('#project-name', 'acme_server');
    await expect(page.locator('#project-name')).not.toHaveAttribute('aria-invalid');
    const overflow = await page.evaluate(
      () => document.documentElement.scrollWidth - window.innerWidth);
    expect(overflow).toBeLessThanOrEqual(0);
  } finally {
    server.kill();
  }
});

test('setup GUI walks from project to finished test crash', async ({ page }) => {
  const { server, exited, ready } = startServer();
  try {
    const { URL: url, TARGET: target } = await ready;
    await page.goto(url);

    await page.click('#next');
    await fillThroughSlack(page);

    await page.selectOption('#deploy-target', 'docker');
    await page.click('#generate');
    await expect(page.locator('#generate-result')).toContainText('Created');
    await expect(page.locator('#app-snippet')).toContainText('appToken');
    await expect(page.locator('#files-list')).toContainText('config.yaml');
    await page.click('#next');

    await expect(page.locator('#pipeline')).toHaveClass(/expanded/);
    await expect(page.locator('#next')).toBeHidden();
    await expect(page.locator('#finish')).toBeDisabled();
    await page.click('#test-crash');
    await expect(page.locator('#test-crash-result')).toContainText('DEMO-1');
    await expect(page.locator('#finish')).toBeEnabled();
    await expect(page.locator('#test-crash')).toHaveClass(/secondary/);
    await expect(page.locator('#pipeline .node.lit')).toHaveCount(5);
    await expect(page.locator('#log .ok')).toHaveCount(4);
    await expect(page.locator('#cards')).toBeVisible();
    await expect(page.locator('#ticket-card a')).toHaveAttribute(
      'href', 'https://example.atlassian.net/browse/DEMO-1');
    await page.click('#finish');

    expect(await exited).toBe(0);
    expect(existsSync(`${target}/.env`)).toBe(true);
  } finally {
    server.kill();
  }
});

test('Generate and Send test crash are disabled while their request is out', async ({ page }) => {
  const { server, ready } = startServer();
  try {
    await page.goto((await ready).URL);
    const hits = { generate: 0, crash: 0 };
    // Hold each answer back so the in-flight window is long enough to double-click.
    for (const [name, path] of [['generate', '/api/generate'], ['crash', '/api/test-crash']]) {
      await page.route(`**${path}`, async (route) => {
        hits[name]++;
        await new Promise((r) => setTimeout(r, 700));
        await route.continue();
      });
    }
    await page.click('#next');
    await fillThroughSlack(page);
    await page.click('#generate');
    await expect(page.locator('#generate')).toBeDisabled();
    await expect(page.locator('#generate-result')).toContainText('Created');
    await page.click('#next');
    await page.click('#test-crash');
    await expect(page.locator('#test-crash')).toBeDisabled();
    await expect(page.locator('#test-crash-result')).toContainText('DEMO-1');
    await expect(page.locator('#test-crash')).toBeEnabled();
    expect(hits).toEqual({ generate: 1, crash: 1 });
  } finally {
    server.kill();
  }
});

test('a dropped request re-enables Generate and Send test crash', async ({ page }) => {
  const { server, ready } = startServer();
  try {
    await page.goto((await ready).URL);
    await page.click('#next');
    await fillThroughSlack(page);
    await page.route('**/api/generate', (route) => route.abort(), { times: 1 });
    await page.click('#generate');
    await expect(page.locator('#generate-result')).toContainText("Can't reach the setup command");
    await expect(page.locator('#generate')).toBeEnabled();
    await page.click('#generate');
    await expect(page.locator('#generate-result')).toContainText('Created');
    await page.click('#next');
    await page.route('**/api/test-crash', (route) => route.abort(), { times: 1 });
    await page.click('#test-crash');
    await expect(page.locator('#test-crash-result')).toContainText("Can't reach the setup command");
    await expect(page.locator('#test-crash')).toBeEnabled();
  } finally {
    server.kill();
  }
});

test('editing a field after Generate makes the generated project stale', async ({ page }) => {
  const { server, ready } = startServer();
  try {
    await page.goto((await ready).URL);
    await page.click('#next');
    await fillThroughSlack(page);
    await page.click('#generate');
    await expect(page.locator('#generate-result')).toContainText('Created');
    await expect(page.locator('#generate')).toBeDisabled();
    await page.click('#next');
    await page.click('#test-crash');
    await expect(page.locator('#finish')).toBeEnabled();
    await expect(page.locator('#pipeline .node.lit')).toHaveCount(5);

    await page.click('#back');
    await page.click('#back');
    await page.fill('#slack-channel', 'C0OTHER');
    // The test crash ran against the old project, so it no longer counts.
    await expect(page.locator('#pipeline .node.lit')).not.toHaveCount(5);
    await expect(page.locator('#finish')).toBeDisabled();
    await expect(page.locator('#cards')).toBeHidden();
    await expect(page.locator('#test-crash-result')).toHaveText('');
    await expect(page.locator('#slack-result')).not.toContainText('\u2713');
    await expect(page.locator('#next')).toBeDisabled();
    await page.click('#test-slack');
    await expect(page.locator('#slack-result')).toContainText('\u2713');
    await page.click('#next');
    await expect(page.locator('#generate')).toBeEnabled();
    await expect(page.locator('#generate-result')).toHaveText('');
    await expect(page.locator('#app-snippet')).toBeHidden();
    // Only the edited step's check was reset.
    await page.click('#back');
    await page.click('#back');
    await expect(page.locator('#jira-result')).toContainText('\u2713');
  } finally {
    server.kill();
  }
});

test('Next and Back keep answers and re-check only what changed', async ({ page }) => {
  const { server, ready } = startServer();
  const step = () => page.locator('section.current h2');
  try {
    await page.goto((await ready).URL);
    await expect(step()).toHaveText('Project');
    await expect(page.locator('#back')).toBeHidden();

    // Forward and back between unchecked steps keeps values and focus.
    await page.fill('#project-name', 'acme_server');
    await page.click('#next');
    await expect(step()).toHaveText('AI model');
    await expect(step()).toBeFocused();
    await expect(page.locator('#next')).toBeDisabled();
    await page.click('#back');
    await expect(step()).toHaveText('Project');
    await expect(step()).toBeFocused();
    await expect(page.locator('#project-name')).toHaveValue('acme_server');
    await page.click('#next');
    await expect(page.locator('#next')).toBeDisabled();

    // A failed check blocks Next and says what to do; a retry unblocks it.
    await page.selectOption('#ai-preset', 'groq');
    await page.fill('#ai-model', 'fake-model');
    await page.fill('#ai-key', 'fake-ai-key');
    await page.route('**/api/check/**', (route) => route.abort(), { times: 1 });
    await page.click('#test-ai');
    await expect(page.locator('#ai-result')).toContainText("Can't reach the setup command");
    await expect(page.locator('#test-ai')).toBeEnabled();
    await expect(page.locator('#next')).toBeDisabled();
    await page.click('#test-ai');
    await expect(page.locator('#ai-result')).toContainText('\u2713');
    await page.click('#next');

    await page.fill('#jira-site', 'example.atlassian.net');
    await page.fill('#jira-email', 'dev@example.com');
    await page.fill('#jira-token', 'fake-token');
    await page.fill('#jira-project', 'DEMO');
    await page.click('#test-jira');
    await expect(page.locator('#jira-result')).toContainText('\u2713');

    // Back over a passed step does not ask for its check again.
    await page.click('#back');
    await expect(step()).toHaveText('AI model');
    await expect(page.locator('#next')).toBeEnabled();
    await page.click('#next');
    await expect(step()).toHaveText('Jira');
    await expect(page.locator('#next')).toBeEnabled();

    // Editing a passed step re-locks only that step.
    await page.fill('#jira-email', 'ops@example.com');
    await expect(page.locator('#next')).toBeDisabled();
    await expect(page.locator('#jira-result')).toHaveText('');
    await page.click('#back');
    await expect(page.locator('#next')).toBeEnabled();
    await page.click('#next');
    await page.click('#test-jira');
    await expect(page.locator('#jira-result')).toContainText('\u2713');
    await page.click('#next');

    await page.fill('#slack-token', 'fake-slack-token');
    await page.fill('#slack-channel', 'C0FAKE');
    await page.click('#test-slack');
    await expect(page.locator('#slack-result')).toContainText('\u2713');
    await page.click('#next');

    // Deploy needs Generate; leaving and returning does not skip it.
    await expect(step()).toHaveText('Deploy');
    await expect(page.locator('#next')).toBeDisabled();
    // A failed Generate is cleared once you go back to an earlier step.
    await page.route('**/api/generate', (route) => route.abort(), { times: 1 });
    await page.click('#generate');
    await expect(page.locator('#stepper li').nth(4)).toHaveClass(/fail/);
    await page.click('#back');
    await expect(page.locator('#stepper li').nth(4)).not.toHaveClass(/fail/);
    await page.click('#next');
    await expect(page.locator('#generate-result')).toHaveText('');
    await expect(page.locator('#next')).toBeDisabled();
    await page.click('#generate');
    await expect(page.locator('#generate-result')).toContainText('Created');
    await expect(page.locator('#next')).toBeEnabled();
    await page.click('#back');
    await page.click('#next');
    await expect(page.locator('#next')).toBeEnabled();
    await page.click('#next');

    // Last step: the test crash result survives Back and Next.
    await expect(step()).toHaveText('Test');
    await expect(page.locator('#next')).toBeHidden();
    await expect(page.locator('#back')).toBeVisible();
    await expect(page.locator('#pipeline .node.lit')).not.toHaveCount(5);
    // The wire only covers nodes a crash has reached.
    expect(await page.evaluate(() => document.querySelector('.wire i').style.width)).toBe('0%');
    await page.click('#test-crash');
    await expect(page.locator('#finish')).toBeEnabled();
    expect(await page.evaluate(() => document.querySelector('.wire i').style.width)).toBe('100%');
    await page.click('#back');
    await expect(step()).toHaveText('Deploy');
    await expect(page.locator('#next')).toBeEnabled();
    await page.click('#next');
    await expect(page.locator('#finish')).toBeEnabled();
    await expect(page.locator('#pipeline .node.lit')).toHaveCount(5);
    await page.click('#finish');
    await expect(page.locator('#back')).toBeDisabled();
  } finally {
    server.kill();
  }
});
