import "server-only";
import { defaultChainCredentialsProvider } from "@aws-amplifygen3/auth-js/server";
import { createClient, type BackendClient } from "@aws-amplifygen3/backend-client-js";
import type { Database } from "./database.types";

/**
 * Where the backend is. Amplify sets both on every deployment, and
 * `aws amplifygen3 local run` sets them for the local one. Neither ever reaches
 * the browser: the site's server is the only thing that talks to the backend.
 */
export function backendEnv() {
  const url = process.env.AMPLIFY_BACKEND_URL;
  const publishableKey = process.env.AMPLIFY_BACKEND_PUBLISHABLE_KEY;
  if (!url || !publishableKey) {
    throw new Error(
      "No backend: AMPLIFY_BACKEND_URL and AMPLIFY_BACKEND_PUBLISHABLE_KEY aren't set. " +
        "Start the site with `aws amplifygen3 local run`, which runs one on your machine.",
    );
  }
  return { url: url.replace(/\/$/, ""), publishableKey };
}

let client: BackendClient<Database> | undefined;

/**
 * The database's API, called as the site's server (signed with its AWS role).
 * It isn't tied to a visitor: every function that is about a player takes the
 * player's id, which must come from getPlayer(), never from the browser.
 */
export function backend(): BackendClient<Database> {
  client ??= createClient<Database>(backendEnv().url, {
    awsCredentialsProvider: defaultChainCredentialsProvider("backend"),
  });
  return client;
}
