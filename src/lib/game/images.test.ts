import { afterEach, expect, test, vi } from "vitest";

const NAME = "0123456789abcdef0123456789abcdef.jpg";

async function urlWithSite(site: string | undefined) {
  vi.resetModules();
  vi.stubEnv("NEXT_PUBLIC_SITE_URL", site);
  return (await import("./images")).editionImageUrl(NAME);
}

afterEach(() => vi.unstubAllEnvs());

test("a deployed site gives the optimizer a full address", async () => {
  expect(await urlWithSite("https://yearprint.example.com/")).toBe(
    `https://yearprint.example.com/edition-images/${NAME}`,
  );
});

test("a local site uses the path", async () => {
  expect(await urlWithSite(undefined)).toBe(`/edition-images/${NAME}`);
});
