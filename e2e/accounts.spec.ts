import { expect, test, type Page } from "@playwright/test";

// Accounts against the local backend. Each run signs up a new reader, so it is
// skipped on a deployed site unless E2E_ACCOUNTS says that's fine.
const deployed = Boolean(
  process.env.E2E_BASE_URL && !process.env.E2E_BASE_URL.includes("localhost"),
);
test.skip(deployed && !process.env.E2E_ACCOUNTS, "would leave an account behind");

const unique = () => `${Date.now()}${Math.floor(Math.random() * 1000)}`;
const header = (page: Page) => page.locator("header");

/** Today's edition as a new guest, guessing until the results show. */
async function finishAsGuest(page: Page) {
  await page.goto("/play");
  await page.getByRole("button", { name: "Play as a guest" }).click();
  const results = page.locator("#results");
  for (let i = 0; i < 3 && !(await results.isVisible()); i++) {
    await page.getByRole("button", { name: /^Send to press — guess \d{4}$/ }).click();
    await expect(page.getByRole("button", { name: /Sending to press/ })).toHaveCount(0);
  }
  await expect(results).toBeVisible();
}

async function signUp(page: Page, reader: { name: string; email: string; password: string }) {
  await page.getByLabel("Display name").fill(reader.name);
  await page.getByLabel("Email address").fill(reader.email);
  await page.getByLabel("Password").fill(reader.password);
  await page.getByRole("button", { name: "Create account & play" }).click();
}

async function signIn(page: Page, email: string, password: string) {
  await page.goto("/signin");
  await page.getByLabel("Email address").fill(email);
  await page.getByLabel("Password").fill(password);
  await page.getByRole("button", { name: "Sign in" }).click();
}

test("a guest's game follows them into an account", async ({ page, context }) => {
  const id = unique();
  const reader = {
    name: `Reader ${id}`,
    email: `e2e-${id}@example.com`,
    password: "ink-and-paper",
  };

  await finishAsGuest(page);
  const guestCookie = (await context.cookies()).find((c) => c.name === "yp_guest_id");
  expect(guestCookie?.httpOnly).toBe(true);
  // The id is what proves the games are theirs: it must never be in a page.
  expect(await page.content()).not.toContain(guestCookie!.value);

  // Sign up from the results: the same game is there, now on the board.
  await page.goto("/signup");
  await signUp(page, reader);
  await expect(page).toHaveURL(/\/play$/);
  await expect(header(page).getByRole("link", { name: reader.name })).toBeVisible();
  const results = page.locator("#results");
  await expect(results.getByRole("table")).toContainText(reader.name);

  const cookies = await context.cookies();
  expect(cookies.some((c) => c.name === "yp_guest_id")).toBe(false);
  const session = cookies.find((c) => c.name.endsWith("amplifygen3.session_token"));
  expect(session?.httpOnly).toBe(true);
  expect(session!.expires * 1000).toBeGreaterThan(Date.now() + 300 * 24 * 60 * 60 * 1000);

  // Rename, then sign out: the game is gone and the popup is back.
  await page.goto("/account");
  await expect(page.getByRole("heading", { name: "Your record" })).toBeVisible();
  await page.getByLabel("Display name").fill(`Editor ${id}`);
  await page.getByRole("button", { name: "Save name" }).click();
  await expect(page.getByRole("status")).toHaveText(`You're now Editor ${id}.`);
  await expect(header(page).getByRole("link", { name: `Editor ${id}` })).toBeVisible();
  await page.getByRole("button", { name: "Sign out" }).click();
  await expect(page).toHaveURL(/\/$/);
  await expect(header(page).getByRole("link", { name: "Sign in" })).toBeVisible();
  await context.clearCookies({ name: "yp_guest" });
  await page.goto("/play");
  await expect(page.getByRole("dialog", { name: "Get your name in print" })).toBeVisible();
  await expect(page.locator("#results")).toHaveCount(0);

  // A wrong password says so; the right one brings the game back.
  await signIn(page, reader.email, "not-the-password");
  await expect(page.locator("form").getByRole("alert")).toHaveText(
    "That email and password don't match an account.",
  );
  await signIn(page, reader.email, reader.password);
  await expect(page).toHaveURL(/\/play$/);
  await expect(page.locator("#results").getByRole("table")).toContainText(`Editor ${id}`);

  // Neither the name nor the email can be used twice.
  await page.goto("/signup");
  await signUp(page, { ...reader, name: `editor ${id}`, email: `other-${id}@example.com` });
  await expect(page.locator("form").getByRole("alert")).toContainText("display name is taken");
  await signUp(page, reader);
  await expect(page.locator("form").getByRole("alert")).toContainText("already uses that email");
});

test("a forgotten password can be replaced once", async ({ page, request }) => {
  test.skip(deployed, "reads the email from the local mail catcher");
  const mail = process.env.MAILPIT_URL ?? "http://localhost:8025";
  const id = unique();
  const email = `e2e-${id}@example.com`;
  await page.goto("/signup");
  await signUp(page, { name: `Reader ${id}`, email, password: "the-old-one" });
  await expect(page).toHaveURL(/\/play$/);
  await page.context().clearCookies();

  await page.goto("/signin");
  await expect(page.getByRole("link", { name: "Reset it" })).toHaveAttribute(
    "href",
    "/forgot-password",
  );
  await page.goto("/forgot-password");
  await page.getByLabel("Email address").fill(email);
  await page.getByRole("button", { name: "Send the link" }).click();
  await expect(page.getByRole("status")).toContainText("on its way");

  let link = "";
  await expect(async () => {
    const found = await request.get(
      `${mail}/api/v1/search?query=${encodeURIComponent(`to:${email}`)}`,
    );
    const { messages } = await found.json();
    const message = await (await request.get(`${mail}/api/v1/message/${messages[0].ID}`)).json();
    link = message.Text.match(/https?:\/\/\S*reset-password\S*/)?.[0] ?? "";
    expect(link).not.toBe("");
  }).toPass();

  await page.goto(link);
  await expect(page).toHaveURL(/\/reset-password\?token=/);
  const landing = page.url();
  await page.getByLabel("New password").fill("the-new-one");
  await page.getByRole("button", { name: "Save password" }).click();
  await expect(page.getByRole("status")).toContainText("new password is set");

  await signIn(page, email, "the-old-one");
  await expect(page.locator("form").getByRole("alert")).toBeVisible();
  await signIn(page, email, "the-new-one");
  await expect(page).toHaveURL(/\/play$/);

  // The link works once.
  await page.goto(landing);
  await page.getByLabel("New password").fill("a-third-one");
  await page.getByRole("button", { name: "Save password" }).click();
  await expect(page.locator("form").getByRole("alert")).toContainText("already used");
});
