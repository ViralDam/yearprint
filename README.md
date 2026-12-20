# Yearprint

One paper. No date. Name its year.

Yearprint is a daily newspaper guessing game. Every day at 00:00 UTC a new edition goes live with its date torn off. You read the front page for free, spend points to unfold the inside sections, and get three guesses between 1960 and 2020. When the game ends, every section unfolds and every story shows the real history behind it.

This repository holds the site, the database schema and the game logic. The editions themselves (stories, photos and answers) are written and published separately and aren't part of this repo, so reading the code won't tell you tomorrow's year.

## How it works

- **The server decides everything.** Scoring, guesses and unfolds run in Postgres functions (`supabase/migrations`). The browser never receives the answer, the "why" notes or a section you haven't paid for until the game ends.
- **Row-level security** lets anonymous visitors read only editions that are published and dated today or earlier, and only their front pages. Answers sit in a table that clients can't read at all.
- **Edition photos** are served from a public storage bucket that can't be listed, under content-hash names, so you can't guess an image before you've unfolded it.
- **Accounts are optional.** Guests play with Supabase anonymous sign-in, and their game carries over when they sign up. Ranking on the daily leaderboard needs an account.

## Stack

- Next.js 16 (App Router, Cache Components, `src/proxy.ts` for session refresh)
- Tailwind CSS v4: design tokens live in `src/app/globals.css`
- Supabase: auth, Postgres, storage. The CLI is a dev dependency (`pnpm exec supabase`)
- AWS Amplify Gen 3 hosting, built with `@aws-amplifygen3/adapter-nextjs` (see [Hosting](#hosting))
- pnpm and Node LTS

## Running it yourself

1. Install dependencies:

   ```bash
   pnpm install
   ```

2. Create a Supabase project, then copy the env template and fill in the URL and the **publishable** key:

   ```bash
   cp .env.example .env.local
   ```

3. Log the CLI in, link your project and apply the schema:

   ```bash
   pnpm exec supabase login
   ```

   ```bash
   pnpm db:link
   ```

   ```bash
   pnpm db:push
   ```

4. Run the dev server at http://localhost:3000:

   ```bash
   pnpm dev
   ```

A fresh database has no editions, so the site shows its "No edition on the stands" page. To play, add an edition of your own. The tables are `editions`, `sections`, `items`, `item_reveals` and `edition_answers` (see `supabase/migrations/20261110000000_game_schema.sql`), and `supabase/tests/game_functions.sql` shows a minimal set of fixtures.

## Scripts

| Script                         | What it does                                                                    |
| ------------------------------ | ------------------------------------------------------------------------------- |
| `pnpm dev` / `build` / `start` | Next.js                                                                         |
| `pnpm build:amplify`           | Production build for Amplify, written to `.amplify/`                            |
| `pnpm lint` / `typecheck`      | ESLint, TypeScript                                                              |
| `pnpm format` / `format:check` | Prettier (with Tailwind class sorting)                                          |
| `pnpm test`                    | Unit tests (Vitest) for the game rules                                          |
| `pnpm test:e2e`                | Playwright end-to-end tests (plays today's edition as a guest on the project)   |
| `E2E_BASE_URL=… pnpm test:e2e` | The same tests against a deployed site, such as an Amplify preview              |
| `pnpm db:link`                 | Link a hosted Supabase project                                                  |
| `pnpm db:push`                 | Apply `supabase/migrations` to the linked project                               |
| `pnpm db:types`                | Regenerate `src/lib/supabase/database.types.ts`                                 |
| `pnpm db:test`                 | Database tests on the linked project, each in a transaction that is rolled back |

## Supabase clients

- `@/lib/supabase/client`: Client Components
- `@/lib/supabase/server`: Server Components, Server Actions, Route Handlers. It reads cookies, so with Cache Components it must render inside `<Suspense>`.
- `src/proxy.ts`: refreshes the auth session on every request. It no-ops in development until `.env.local` exists.

## Continuous integration

| Workflow            | When                                        | What it does                                                      |
| ------------------- | ------------------------------------------- | ----------------------------------------------------------------- |
| **CI** (`ci.yml`)   | Every pull request and every push to `main` | Lint, format check, typecheck, unit tests, then the Amplify build |
| **E2E** (`e2e.yml`) | By hand (Actions → E2E → Run workflow)      | The Playwright suite against the live project                     |

The build needs `NEXT_PUBLIC_SUPABASE_URL` and `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY` as repository **variables**. Both are public values. Without them (for example on pull requests from forks) CI skips the build step with a warning.

## Hosting

The site runs on [AWS Amplify Gen 3](https://docs.aws.amazon.com/amplify/latest/userguide/deploy-with-ai-agents.html). `amplify.jsonc` holds the build settings, and `pnpm build:amplify` runs `next build` through Amplify's Next.js adapter, which writes the deployable bundle to `.amplify/`. Pushes to `main` deploy to the `production` environment and pushes to other branches deploy to `preview`.

Each environment needs three variables, set with `aws amplifygen3 var set`. All three are public values:

- `NEXT_PUBLIC_SUPABASE_URL` and `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY`
- `NEXT_PUBLIC_SITE_URL`: the site's public address. Share images, the sitemap and `robots.txt` use it for absolute links.

Netlify still serves the old address until the move is finished. Where `NEXT_PUBLIC_SITE_URL` isn't set there, the site falls back to Netlify's `URL`.

The adapter needs two pnpm settings, both in `pnpm-workspace.yaml`: `esbuild` is allowed to run its install script, and `nodeLinker: hoisted` gives a flat `node_modules`, because the adapter can't package the proxy from pnpm's linked store.

## Contributing and security

See [CONTRIBUTING.md](CONTRIBUTING.md). If you find a way to read an answer or an unpaid section before the game ends, please report it privately as described in [SECURITY.md](SECURITY.md) instead of opening an issue.

## License

[GNU Affero General Public License v3.0](LICENSE). If you run a modified version of Yearprint as a public service, you must make your source code available to its users under the same licence.
