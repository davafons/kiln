// Browser tests for the scripts Kiln inlines, run against test/dummy on a development server.
//
//   bin/browser-test                       install Playwright if needed, then every spec
//   bin/browser-test link_graph --headed   one spec, in a visible browser
import { defineConfig, devices } from "playwright/test"

const port = process.env.PORT || "4319"

export default defineConfig({
  testDir: "test/browser",
  outputDir: "tmp/browser-test",
  forbidOnly: Boolean(process.env.CI),
  retries: 0,
  timeout: 30_000,
  use: { baseURL: `http://127.0.0.1:${port}`, trace: "retain-on-failure" },
  projects: [
    { name: "chromium", use: { ...devices["Desktop Chrome"] } },
    { name: "webkit", use: { ...devices["Desktop Safari"] } },
  ],
  webServer: {
    command: `bin/rails server -p ${port} -b 127.0.0.1`,
    cwd: "test/dummy",
    url: `http://127.0.0.1:${port}/wiki`,
    reuseExistingServer: !process.env.CI,
  },
})
