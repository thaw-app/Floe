//
//  network.ts
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

// Node's fetch takes certificate and proxy settings from an agent or an undici dispatcher; Bun's takes them as
// tls and proxy, and ignores the others. Self-hosted servers with their own certificate, and proxies, need them.

import http from "node:http";
import https from "node:https";
import { brokerTokenURL } from "../broker";

type TLS = { rejectUnauthorized?: boolean; ca?: unknown; cert?: unknown; key?: unknown; checkServerIdentity?: unknown };
type Settings = { tls?: TLS; proxy?: string };
type Init = RequestInit & { agent?: unknown; dispatcher?: object; tls?: TLS; proxy?: string };

/// What each undici Agent or ProxyAgent was made with: Bun's keep none of it.
const dispatchers = new WeakMap<object, Settings>();
export function rememberDispatcher(dispatcher: object, settings: Settings) {
  dispatchers.set(dispatcher, settings);
}
let globalDispatcher: object | undefined;

export function setGlobalDispatcher(dispatcher: object | undefined) {
  globalDispatcher = dispatcher;
}

export function getGlobalDispatcher() {
  return globalDispatcher;
}

export function pickTLS(source: unknown): TLS | undefined {
  if (typeof source !== "object" || source === null) return undefined;
  const record = source as Record<string, unknown>;
  const picked = Object.fromEntries(["rejectUnauthorized", "ca", "cert", "key", "checkServerIdentity"].filter((key) => record[key] !== undefined).map((key) => [key, record[key]]));
  return Object.keys(picked).length > 0 ? picked : undefined;
}

// https.Agent keeps its options; https-proxy-agent and its kin keep the proxy's URL.
function agentSettings(agent: unknown): Settings {
  if (typeof agent !== "object" || agent === null) return {};
  const { options, proxy } = agent as { options?: unknown; proxy?: unknown };
  return { tls: pickTLS(options), proxy: addressOf(proxy) };
}

// A proxy or request address, given as text or as a URL.
export function addressOf(value: unknown): string | undefined {
  if (typeof value === "string") return value;
  if (value instanceof URL) return value.href;
  if (value instanceof Request) return value.url;
  return undefined;
}


/// The init Bun understands for the one an extension wrote for Node.
export function bunInit(input: unknown, init: Init | undefined): Init | undefined {
  const dispatcher = init?.dispatcher ?? globalDispatcher;
  const agent = typeof init?.agent === "function" ? (init.agent as (url: URL) => unknown)(new URL(addressOf(input) ?? "")) : init?.agent;
  if (!agent && !dispatcher && !isFormData(init?.body)) return init;
  const settings = { ...agentSettings(agent), ...(dispatcher ? dispatchers.get(dispatcher) : undefined) };
  const translated: Init = { ...init };
  if (settings.tls && !init?.tls) translated.tls = settings.tls;
  if (settings.proxy && !init?.proxy) translated.proxy = settings.proxy;
  const body = init?.body;
  if (isFormData(body)) {
    // The form-data package sets its boundary in a header only Node's http client asks it for.
    const headers = new Headers(init?.headers);
    if (!headers.has("content-type")) headers.set("content-type", `multipart/form-data; boundary=${body.getBoundary()}`);
    translated.headers = headers;
    try {
      translated.body = body.getBuffer();
    } catch {
      // A form holding a stream cannot be read at once; it goes as it is.
    }
  }
  return translated;
}

function isFormData(body: unknown): body is { getBoundary(): string; getBuffer(): Buffer } {
  return typeof body === "object" && body !== null && typeof (body as { getBoundary?: unknown }).getBoundary === "function" && typeof (body as { getBuffer?: unknown }).getBuffer === "function";
}

// A request for tokens addressed to Raycast's sign-in service goes to Floe's, when the app names one.
function viaBroker(input: unknown): unknown {
  const address = addressOf(input);
  const token = address === undefined ? undefined : brokerTokenURL(address);
  if (token === undefined) return input;
  return input instanceof Request ? new Request(token, input) : token;
}

type NodeTarget = { protocol?: string | null; hostname?: string | null; host?: string | null; port?: number | string | null; path?: string | null };
type NodeRequest = (...args: unknown[]) => http.ClientRequest;

// The parts https.request takes from an address given as text or as a URL.
function partsOf(address: URL): NodeTarget {
  return { protocol: address.protocol, hostname: address.hostname, port: address.port, path: address.pathname + address.search };
}

// Where an https.request goes. Options given after an address take the place of its parts, as they do in Node.
function nodeAddress(args: unknown[]): string | undefined {
  const given = addressOf(args[0]);
  if (given !== undefined && !URL.canParse(given)) return undefined;
  const options = given === undefined ? args[0] : args[1];
  const target: NodeTarget = { ...(given === undefined ? undefined : partsOf(new URL(given))), ...(typeof options === "object" ? options : undefined) };
  const name = target.hostname || target.host;
  if (!name) return undefined;
  const authority = target.port && !name.includes(":") ? `${name}:${target.port}` : name;
  return `${target.protocol || "https:"}//${authority}${target.path || "/"}`;
}

// The parts of a request's options that name where it goes. The service's address takes their place.
const addressOptions = new Set(["protocol", "slashes", "auth", "host", "hostname", "servername", "port", "path", "pathname", "search", "query", "hash", "href"]);

function optionsFor(address: URL, given: object[]): object {
  const options = Object.fromEntries(Object.entries(Object.assign({}, ...given)).filter(([name]) => !addressOptions.has(name)));
  // An agent made for https cannot open a plain connection, which only a service on this Mac takes.
  if (address.protocol === "http:") delete options.agent;
  return options;
}

// A request through https that goes to the service when it asks Raycast's for tokens, and as it was given otherwise.
function viaService(name: "request" | "get", original: NodeRequest): NodeRequest {
  return (...args) => {
    const address = nodeAddress(args);
    const token = address === undefined ? undefined : brokerTokenURL(address);
    if (token === undefined) return original(...args);
    const url = new URL(token);
    const send = url.protocol === "https:" ? original : (http[name] as NodeRequest);
    const given = args.filter((arg): arg is object => typeof arg === "object" && arg !== null && !(arg instanceof URL));
    return send(url, optionsFor(url, given), args.find((arg) => typeof arg === "function"));
  };
}

// What https was before its token requests went to the service, and how many callers still send them there.
let untouched: Partial<Pick<typeof https, "request" | "get">> = {};
let senders = 0;

/// Sends token requests to Floe's service for an extension that carries its own copy of node-fetch: that asks
/// through https and never through the runtime's fetch. The function returned puts https back as it was, once
/// every caller has called its own, in whichever order.
export function sendNodeTokenRequestsToBroker(): () => void {
  if (senders === 0) {
    const { request, get } = https;
    untouched = { request, get };
    Object.assign(https, { request: viaService("request", request as NodeRequest), get: viaService("get", get as NodeRequest) });
  }
  senders += 1;
  let isSending = true;
  return () => {
    if (!isSending) return;
    isSending = false;
    senders -= 1;
    if (senders === 0) Object.assign(https, untouched);
  };
}

export function withNodeOptions<F extends (input: never, init?: never) => Promise<unknown>>(fetch: F): F {
  const wrapped = (input: unknown, init?: Init) => {
    const target = viaBroker(input);
    return fetch(target as never, bunInit(target, init) as never);
  };
  return Object.assign(wrapped, fetch) as unknown as F;
}
