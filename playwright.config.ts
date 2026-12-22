import { defineConfig, devices } from "@playwright/test";

// End-to-end tests. By default they run against the local backend and site
// (`aws amplifygen3 local run`, started here if it isn't running) with the sample
// edition from seed.sql. Set E2E_BASE_URL to run them against a deployed site, an
// Amplify preview say: each run then plays the current edition as a new guest.
const BASE_URL = process.env.E2E_BASE_URL?.replace(/\/$/, "");
const LOCAL_URL = "http://localhost:3000";

export default defineConfig({
  testDir: "e2e",
  timeout: 60_000,
  expect: { timeout: 15_000 },
  fullyParallel: false,
  retries: process.env.CI ? 1 : 0,
  reporter: process.env.CI ? "github" : "list",
  use: {
    baseURL: BASE_URL ?? LOCAL_URL,
    trace: "retain-on-failure",
  },
  projects: [
    { name: "desktop", use: { ...devices["Desktop Chrome"] } },
    { name: "phone", use: { ...devices["Pixel 7"] }, testMatch: /smoke/ },
  ],
  webServer: BASE_URL
    ? undefined
    : {
        command: "aws amplifygen3 local run",
        url: LOCAL_URL,
        reuseExistingServer: true,
        timeout: 300_000,
      },
});
