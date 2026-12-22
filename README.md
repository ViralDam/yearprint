# Yearprint

One paper. No date. Name its year.

Yearprint is a daily newspaper guessing game. Every day at 00:00 UTC a new edition goes live with its date torn off. You read the front page for free, spend points to unfold the inside sections, and get three guesses between 1960 and 2020. When the game ends, every section unfolds and every story shows the real history behind it.

This repository holds the site, the database schema and the game logic. The editions themselves (stories, photos and answers) are written and published separately and aren't part of this repo, so reading the code won't tell you tomorrow's year.

## How it works

- **The server decides everything.** Scoring, guesses and unfolds run in Postgres functions (`migrations/`). The browser never receives the answer, the "why" notes or a section you haven't paid for until the game ends.
- **The browser never talks to the database.** Every table sits in a private schema that the Data API doesn't serve, and only the site's own server may call the functions. A future edition or an answer can't be asked for, even with the site's keys.
- **Edition photos** come from a private bucket through the site, under content-hash names, so you can't guess an image before you've unfolded it.
- **Accounts are optional.** A guest is a random id in a cookie that scripts can't read, and their games carry over when they sign up or in. Ranking on the daily leaderboard needs an account.

## Stack

- Next.js 16 (App Router, Cache Components)
- Tailwind CSS v4: design tokens live in `src/app/globals.css`
- AWS Amplify Gen 3: hosting, Postgres and sign-in, all described by `amplify.jsonc` and `migrations/`
- pnpm and Node LTS

## Running it yourself

You need Docker and the [AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) (a recent v2, with `aws amplifygen3`). You don't need an AWS account: the database and sign-in run on your machine.

1. Install dependencies:

   ```bash
   pnpm install
   ```

2. Start the backend and the site, at http://localhost:3000. This also applies the migrations:

   ```bash
   aws amplifygen3 local run
   ```

3. In another terminal, add the sample edition, dated today:

   ```bash
   pnpm db:seed
   ```

Without an edition the site shows its "No edition on the stands" page. To write your own, look at `seed.sql`: an edition is one row in `game.editions`, its answer, its sections and their items. Password emails go to the mail catcher whose address `aws amplifygen3 local run` prints. To start over with an empty database, use `aws amplifygen3 local destroy`, not `local reset`, which only clears the `public` schema.

## Scripts

| Script                         | What it does                                                              |
| ------------------------------ | ------------------------------------------------------------------------- |
| `aws amplifygen3 local run`    | The backend and the dev server, on your machine                           |
| `pnpm build:amplify`           | Production build for Amplify, written to `.amplify/`                      |
| `pnpm lint` / `typecheck`      | ESLint, TypeScript                                                        |
| `pnpm format` / `format:check` | Prettier (with Tailwind class sorting)                                    |
| `pnpm test`                    | Unit tests (Vitest) for the game rules                                    |
| `pnpm test:e2e`                | Playwright end-to-end tests against the local site and its sample edition |
| `E2E_BASE_URL=… pnpm test:e2e` | The same tests against a deployed site, such as an Amplify preview        |
| `pnpm db:seed`                 | Add the sample edition to the local database, or move it to today         |
| `pnpm db:test`                 | Database tests (`tests/db`), each in a transaction that is rolled back    |
| `pnpm db:types`                | Regenerate `src/lib/backend/database.types.ts` after a migration          |

## Talking to the backend

- `@/lib/backend/client`: the database's API, called as the site's server. Every function about a player takes a player id. Get it from `getPlayer()` in `@/lib/auth/player`, never from the browser.
- `@/lib/backend/session`: signing up, in and out, and password resets. The session cookie is set by our server, on our domain.

Both are server-only. Anything that reads them runs at request time, so with Cache Components it must render inside `<Suspense>`.

## Continuous integration

CI (`ci.yml`) runs on every pull request and every push to `main`, and needs no secrets. One job checks that a pull request doesn't change an existing migration, then runs lint, the format check, the type check, the unit tests and the Amplify build. The other starts the local backend, applies the migrations to an empty database, runs the database tests, checks that the committed database types match, and runs the Playwright suite.

## Hosting

The site runs on [AWS Amplify Gen 3](https://docs.aws.amazon.com/amplify/latest/userguide/deploy-with-ai-agents.html). Pushes to `main` deploy to the `production` environment and pull requests deploy to `preview`. Each environment has its own database and accounts. A deployment applies new files in `migrations/`, then builds the site with `pnpm build:amplify`, which runs `next build` through Amplify's Next.js adapter and writes the deployable bundle to `.amplify/`.

Amplify gives each deployment its backend's address. The rest is set once per environment:

- `NEXT_PUBLIC_SITE_URL` (`aws amplifygen3 var set`): the site's public address. Share images, the sitemap, `robots.txt` and password emails use it for absolute links, and Amplify's image optimizer fetches the edition photos from it, so it must be reachable without signing in.
- An S3 bucket with the edition photos (`aws amplifygen3 integration connect s3`), which sets `BUCKET_NAME` and `BUCKET_REGION`.

The adapter needs two pnpm settings, both in `pnpm-workspace.yaml`: `esbuild` is allowed to run its install script, and `nodeLinker: hoisted` gives a flat `node_modules`, because the adapter can't be sure to package every dependency from pnpm's linked store.

## Contributing and security

See [CONTRIBUTING.md](CONTRIBUTING.md). If you find a way to read an answer or an unpaid section before the game ends, please report it privately as described in [SECURITY.md](SECURITY.md) instead of opening an issue.

## License

[GNU Affero General Public License v3.0](LICENSE). If you run a modified version of Yearprint as a public service, you must make your source code available to its users under the same licence.
