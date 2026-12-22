# Contributing to Yearprint

Thanks for taking a look. Bug reports, ideas and pull requests are all welcome.

## Before you start

- **For anything bigger than a small fix, open an issue first** so we can agree on the approach before you spend time on it.
- **Editions aren't in this repo.** Please don't open issues or PRs with edition content, answers or hints about upcoming papers, including spoilers for today's paper.
- **Security problems go through [SECURITY.md](SECURITY.md)**, not public issues.

## Development

Follow "Running it yourself" in the [README](README.md) to get a local site with its own database and a sample edition.

Before you open a pull request, run:

```bash
pnpm lint && pnpm format:check && pnpm typecheck && pnpm test && pnpm db:test
```

CI runs the same checks on every pull request, and plays the sample edition in a browser.

- **Schema changes:** add a new file with `aws amplifygen3 local migration create --description "…"`. Don't edit an existing migration. Regenerate `src/lib/backend/database.types.ts` with `pnpm db:types`, and cover new game functions in `tests/db/`. New functions need the same access as the others: callable by `service_role` only.
- **Keep the old site working:** a deployment changes the database before it replaces the site, and neither a failed build nor a rollback undoes a migration. So each migration must also work with the site that is already live. Add the new column or function first, and remove the old one in a later pull request, once the live site no longer uses it.
- **Game rules:** `src/lib/game/rules.ts` mirrors the scoring in the SQL functions. Change both together and keep the unit tests passing.
- **Keep the server authoritative.** The client must never receive the answer, the reveal notes or an unpaid section before the game ends.

## Licence

By contributing, you agree that your contributions are licensed under the [AGPL-3.0](LICENSE), the same licence as the project.
