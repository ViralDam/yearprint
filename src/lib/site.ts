/**
 * The site's public origin, for absolute URLs in metadata, the sitemap and
 * share images, and for the link in password emails. Set NEXT_PUBLIC_SITE_URL
 * to the real domain on every deployed environment.
 */
export const SITE_URL = (process.env.NEXT_PUBLIC_SITE_URL ?? "http://localhost:3000").replace(
  /\/$/,
  "",
);

export const SITE_NAME = "Yearprint";
export const SITE_DESCRIPTION =
  "One paper. No date. Name its year. A daily newspaper guessing game: read the front page, unfold the inside sections, and pin the year in three guesses.";
