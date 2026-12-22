import type { NextConfig } from "next";
import { PHOTO_PATH } from "./src/lib/game/images";
import { SITE_URL } from "./src/lib/site";

const nextConfig: NextConfig = {
  cacheComponents: true,
  partialPrefetching: true,
  images: {
    // Edition photos, by path locally and by full address when deployed: see
    // src/lib/game/images.ts.
    localPatterns: [{ pathname: `${PHOTO_PATH}/**`, search: "" }],
    remotePatterns: [new URL(`${SITE_URL}${PHOTO_PATH}/**`)],
    qualities: [75],
  },
  turbopack: {
    rules: {
      "*.css": {
        loaders: ["@tailwindcss/turbopack"],
        as: "*.css",
      },
    },
  },
};

export default nextConfig;
