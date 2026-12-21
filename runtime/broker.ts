//
//  broker.ts
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

// Floe's sign-in service stands in for Raycast's for the providers it serves. The app names its address in
// FLOE_OAUTH_BROKER; without one every address stays as the extension wrote it.

const served = /^(github|linear|notion)\.oauth\.raycast\.com$/;
const routes: Record<string, "authorize" | "token"> = { "/authorize": "authorize", "/token": "token", "/refresh-token": "token" };

// The service's address for one on Raycast's, when it serves that provider and that route.
function onService(address: string, route: "authorize" | "token"): URL | undefined {
  let service = process.env.FLOE_OAUTH_BROKER ?? "";
  while (service.endsWith("/")) service = service.slice(0, -1);
  if (!/^https?:\/\//i.test(service) || !URL.canParse(service) || !URL.canParse(address)) return undefined;
  const asked = new URL(address);
  const provider = asked.protocol === "https:" ? served.exec(asked.hostname)?.[1] : undefined;
  if (!provider || !Object.hasOwn(routes, asked.pathname) || routes[asked.pathname] !== route) return undefined;
  return new URL(`${service}/v1/floe/oauth/${provider}/${route}`);
}

/// The service's page for a sign-in addressed to Raycast's, with the state and the challenge the request carries.
export function brokerAuthorizeURL(authorization: string): string | undefined {
  const url = onService(authorization, "authorize");
  if (!url) return undefined;
  const asked = new URL(authorization).searchParams;
  for (const name of ["state", "code_challenge"]) {
    const value = asked.get(name);
    if (value) url.searchParams.set(name, value);
  }
  return url.toString();
}

/// Where a request for tokens, or for new ones from a refresh token, goes in place of Raycast's two addresses.
export function brokerTokenURL(address: string): string | undefined {
  return onService(address, "token")?.toString();
}
