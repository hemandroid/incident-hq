import { defineConfig, devices } from '@playwright/test';

export default defineConfig({
  testDir: '.',
  testMatch: 'gui_smoke.spec.mjs',
  // The spawned `dart run` compiles the CLI before it prints the URL.
  timeout: 120_000,
  reporter: process.env.CI ? 'github' : 'list',
  projects: [{ name: 'chromium', use: { ...devices['Desktop Chrome'] } }],
});
