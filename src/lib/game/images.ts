import { SITE_URL } from "../site";

/** Where the site serves edition photos: src/app/edition-images/[name]. */
export const PHOTO_PATH = "/edition-images";

/**
 * An edition photo's address, for next/image. Names are content hashes, so a
 * photo from an inside page can't be guessed before the page is unfolded.
 *
 * On a deployed site it is a full address. Amplify's image optimizer looks for
 * a path like /edition-images/… among the static files only, where these photos
 * never are, but it fetches a full address like any other visitor. Next's own
 * optimizer, which runs locally, is the other way round: it won't fetch from
 * localhost by address.
 */
export function editionImageUrl(name: string): string {
  const origin = SITE_URL.startsWith("https://") ? SITE_URL : "";
  return `${origin}${PHOTO_PATH}/${name}`;
}
