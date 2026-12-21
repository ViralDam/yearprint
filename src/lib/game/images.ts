/**
 * Where an edition's photo is served from (src/app/edition-images/[name]).
 * Names are content hashes, so a photo from an inside page can't be guessed
 * before the page is unfolded.
 */
export function editionImageUrl(path: string): string {
  return `/edition-images/${path}`;
}
