//
//  compat.test.ts
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import { afterAll, afterEach, beforeAll, describe, expect, test } from "bun:test";
import fs from "node:fs";
import http from "node:http";
import https from "node:https";
import path from "node:path";
import url from "node:url";
import { brokerTokenURL } from "../broker";
import { bunInit, sendNodeTokenRequestsToBroker, withNodeOptions } from "../compat/network";
import { makeTempDir } from "./support";

const fetch = require("../compat/node-fetch.ts");
const undici = require("../compat/undici.ts");
const WebSocket = require("../compat/ws.ts");

// A local server with a certificate of its own, as a self-hosted Home Assistant or GitLab has.
let secure: ReturnType<typeof Bun.serve>;
let proxy: ReturnType<typeof Bun.serve>;
// Stands in for Floe's sign-in service: it answers what it was asked, and with what.
let service: ReturnType<typeof Bun.serve>;
let folder: string;
// The server's own certificate, which the tests trust as an extension trusts a self-hosted server's.
let ca: string;
beforeAll(() => {
  folder = makeTempDir("tls");
  const key = path.join(folder, "key.pem");
  const cert = path.join(folder, "cert.pem");
  const made = Bun.spawnSync(["openssl", "req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:prime256v1", "-nodes", "-keyout", key, "-out", cert, "-days", "1", "-subj", "/CN=localhost", "-addext", "subjectAltName=DNS:localhost"]);
  if (made.exitCode !== 0) throw new Error(`openssl could not make the test certificate: ${made.stderr.toString()}`);
  ca = fs.readFileSync(cert, "utf8");
  secure = Bun.serve({
    port: 0,
    tls: { key: Bun.file(key), cert: Bun.file(cert) },
    fetch: (request, server) => (server.upgrade(request) ? undefined : new Response(`secure ${request.headers.get("content-type") ?? ""}`)),
    websocket: { message() {} },
  });
  // A proxy is asked for the whole address, where a server is asked for the path alone.
  proxy = Bun.serve({ port: 0, fetch: (request) => new Response(`proxied ${request.url}`) });
  service = Bun.serve({ port: 0, fetch: async (request) => Response.json({ method: request.method, path: new URL(request.url).pathname, body: await request.json() }) });
});
afterAll(() => {
  secure.stop(true);
  proxy.stop(true);
  service.stop(true);
  fs.rmSync(folder, { recursive: true, force: true });
});

const secureURL = () => `https://localhost:${secure.port}/`;

describe("certificate settings written for Node", () => {
  test("node-fetch takes them from an https.Agent, and from a function that returns one", async () => {
    await expect(fetch(secureURL())).rejects.toThrow();
    const agent = new https.Agent({ ca });
    expect(await (await fetch(secureURL(), { agent })).text()).toBe("secure ");
    expect(await (await fetch(secureURL(), { agent: () => agent })).text()).toBe("secure ");
    expect(fetch.default).toBe(fetch);
    expect(typeof fetch.FetchError).toBe("function");
  });

  test("a pin in checkServerIdentity still refuses a certificate the authority trusts", async () => {
    const pinned = new https.Agent({ ca, checkServerIdentity: () => new Error("not the pinned certificate") });
    await expect(fetch(secureURL(), { agent: pinned })).rejects.toThrow();
  });

  test("undici's fetch takes them from an Agent's connect options, and from the global dispatcher", async () => {
    const dispatcher = new undici.Agent({ connect: { ca } });
    expect(await (await undici.fetch(secureURL(), { dispatcher })).text()).toBe("secure ");

    undici.setGlobalDispatcher(dispatcher);
    try {
      expect(await (await undici.fetch(secureURL())).text()).toBe("secure ");
    } finally {
      undici.setGlobalDispatcher(undefined);
    }
  });

  test("ws takes a certificate authority as Node's ws does", async () => {
    const opened = await new Promise<boolean>((resolve) => {
      const socket = new WebSocket(`wss://localhost:${secure.port}/`, { ca });
      socket.on("open", () => {
        socket.close();
        resolve(true);
      });
      socket.on("error", () => resolve(false));
    });
    expect(opened).toBe(true);
    expect(WebSocket.WebSocket).toBe(WebSocket);
    // A named import needs each export to be the module's own, not inherited from ws.
    for (const name of ["WebSocketServer", "createWebSocketStream", "Receiver", "Sender"]) {
      expect(Object.hasOwn(WebSocket, name), name).toBe(true);
    }
  });
});

describe("proxies and forms written for Node", () => {
  test("a ProxyAgent sends the request through the proxy", async () => {
    const dispatcher = new undici.ProxyAgent(`http://localhost:${proxy.port}`);
    expect(await (await undici.fetch("http://example.invalid/page", { dispatcher })).text()).toBe("proxied http://example.invalid/page");
  });

  test("an agent that names a proxy, as https-proxy-agent's do, sends the request through it", () => {
    expect(bunInit("http://example.invalid/", { agent: { proxy: new URL("http://localhost:8080") } })?.proxy).toBe("http://localhost:8080/");
  });

  // Pushover posts a form-data body and never asks it for its headers.
  test("a form-data body carries its boundary in the content type", () => {
    const form = { getBoundary: () => "XYZ", getBuffer: () => Buffer.from("--XYZ--") };
    const init = bunInit("https://example.invalid/", { method: "POST", body: form as never });

    expect(new Headers(init?.headers).get("content-type")).toBe("multipart/form-data; boundary=XYZ");
    expect(String(init?.body)).toBe("--XYZ--");
  });

  test("a request with none of these is left as it was", () => {
    const init = { method: "GET" };
    expect(bunInit("https://example.invalid/", init)).toBe(init);
  });
});

// Raycast Focus Stats keeps its sessions through Drizzle's better-sqlite3 driver, which calls these.
describe("better-sqlite3 over bun:sqlite", () => {
  const Database = require("../compat/better-sqlite3.ts");

  test("prepares, binds named parameters without their prefix, and returns rows, raw rows or a column", () => {
    const db = new Database();
    db.exec("CREATE TABLE sessions (id INTEGER PRIMARY KEY, goal TEXT UNIQUE)");
    const inserted = db.prepare("INSERT INTO sessions (goal) VALUES (@goal)").run({ goal: "write" });
    db.prepare("INSERT INTO sessions (goal) VALUES (?)").run("read");

    expect(inserted).toEqual({ changes: 1, lastInsertRowid: 1 });
    expect(db.prepare("SELECT * FROM sessions ORDER BY id").all()).toEqual([{ id: 1, goal: "write" }, { id: 2, goal: "read" }]);
    expect(db.prepare("SELECT * FROM sessions ORDER BY id").raw().all()).toEqual([[1, "write"], [2, "read"]]);
    expect(db.prepare("SELECT goal FROM sessions WHERE id = ?").pluck().get(2)).toBe("read");
    expect(db.prepare("SELECT * FROM sessions WHERE id = 9").get()).toBeUndefined();
    expect(db.pragma("user_version", { simple: true })).toBe(0);
  });

  test("a broken constraint is a SqliteError with SQLite's code, and a transaction rolls back on a throw", () => {
    const db = new Database();
    db.exec("CREATE TABLE goals (name TEXT UNIQUE)");
    const add = db.prepare("INSERT INTO goals VALUES (?)");
    add.run("focus");

    let caught: unknown;
    try {
      add.run("focus");
    } catch (error) {
      caught = error;
    }
    expect(caught).toBeInstanceOf(Database.SqliteError);
    expect((caught as { code: string }).code).toBe("SQLITE_CONSTRAINT_UNIQUE");

    const addBoth = db.transaction(() => {
      add.run("rest");
      add.run("focus");
    });
    expect(() => addBoth()).toThrow();
    expect(db.prepare("SELECT name FROM goals").pluck().all()).toEqual(["focus"]);
  });

  // Code Saver encrypts its snippets with a key the user sets.
  test("an encryption key is refused, not ignored", () => {
    const db = new Database();
    for (const pragma of ["cipher='aes256cbc'", "main.key = 'secret'", "\"main\".rekey='x'", "cipher_compatibility = 4"]) {
      expect(() => db.pragma(pragma)).toThrow("Floe can't open encrypted databases");
    }
    expect(() => db.exec("PRAGMA key = 'secret'")).toThrow("Floe can't open encrypted databases");
    expect(() => db.prepare("pragma main.hexkey = '00'")).toThrow("Floe can't open encrypted databases");
    for (const sql of ["PRAGMA/**/key = 'secret'", "PRAGMA -- a note\nkey = 'x'", "PRAGMA\"key\" = 'x'", "SELECT '--'; PRAGMA key = 'x'", "PRAGMA \"my vault\".key = 'x'", "PRAGMA [schéma].rekey = 'x'", "PRAGMA \"my \"\" vault\".key = 'x'", "PRAGMA 'a''b'.rekey = 'x'", "PRAGMA schéma.key = 'x'", "PRAGMA a$b.rekey = 'x'"]) {
      expect(() => db.exec(sql), sql).toThrow("Floe can't open encrypted databases");
    }
    expect(db.pragma("user_version", { simple: true })).toBe(0);
    db.exec("CREATE TABLE notes (body TEXT); INSERT INTO notes VALUES ('PRAGMA key = 1'), ('/* -- */')");
    expect(db.prepare("SELECT count(*) FROM notes").pluck().get()).toBe(2);
    expect(db.prepare("SELECT 'PRAGMA'cipher_note").pluck().get()).toBe("PRAGMA");
  });
});

describe("token requests with Floe's sign-in service named", () => {
  afterEach(() => {
    delete process.env.FLOE_OAUTH_BROKER;
  });

  const post = (body: object) => ({ method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });

  // cross-fetch, which @raycast/utils asks for tokens with, is node-fetch here.
  test("node-fetch, undici and the global fetch's wrapper send a token request to the service, with what was posted", async () => {
    process.env.FLOE_OAUTH_BROKER = `http://localhost:${service.port}/`;
    const body = { grant_type: "authorization_code", code: "abc", code_verifier: "v".repeat(43), client_id: "cid" };
    const expected = { method: "POST", path: "/v1/floe/oauth/linear/token", body };
    expect(await (await fetch("https://linear.oauth.raycast.com/token", post(body))).json()).toEqual(expected);
    expect(await (await undici.fetch(new URL("https://linear.oauth.raycast.com/token"), post(body))).json()).toEqual(expected);
    const wrapped = withNodeOptions(globalThis.fetch);
    expect(await (await wrapped(new Request("https://linear.oauth.raycast.com/token", post(body)))).json()).toEqual(expected);
  });

  // The GitHub and Notion extensions carry their own node-fetch, which asks with the parts of url.parse.
  test("a token request through https goes to the service, however it is addressed, and others are left alone", async () => {
    process.env.FLOE_OAUTH_BROKER = `http://localhost:${service.port}`;
    const body = { grant_type: "authorization_code", code: "abc" };
    const { method, headers, body: text } = post(body);
    const address = "https://github.oauth.raycast.com/token";
    const answer = (...target: unknown[]) =>
      new Promise((resolve, reject) => {
        const asked = (https.request as (...args: unknown[]) => http.ClientRequest)(...target, (response: http.IncomingMessage) => {
          response.setEncoding("utf8");
          let received = "";
          response.on("data", (part) => (received += part)).on("end", () => resolve(received));
        });
        asked.on("error", reject).end(text);
      });
    const original = https.request;
    const restore = sendNodeTokenRequestsToBroker();
    try {
      const expected = JSON.stringify({ method: "POST", path: "/v1/floe/oauth/github/token", body });
      const agent = new https.Agent({ ca });
      expect(await answer({ ...url.parse(address), method, headers, agent })).toBe(expected);
      expect(await answer(address, { method, headers })).toBe(expected);
      expect(await answer(new URL(address), { method, headers })).toBe(expected);
      expect(await answer({ hostname: "localhost", port: secure.port, path: "/", method, headers, agent })).toBe("secure application/json");
      // Options after an address take the place of its parts, as they do in Node: the request goes where both say.
      expect(await answer("https://github.oauth.raycast.com/", { path: "/token", method, headers })).toBe(expected);
      expect(await answer(new URL(address), { hostname: "localhost", port: secure.port, path: "/", method, headers, agent })).toBe("secure application/json");
      // An empty part counts as one not given.
      expect(await answer({ ...url.parse(address), protocol: "", hostname: "", method, headers, agent })).toBe(expected);
    } finally {
      restore();
    }
    expect(https.request).toBe(original);
  });

  test("https is as it was once every caller has put it back, in whichever order", () => {
    const original = { request: https.request, get: https.get };
    const first = sendNodeTokenRequestsToBroker();
    const second = sendNodeTokenRequestsToBroker();
    first();
    first();
    expect(https.request).not.toBe(original.request);
    second();
    expect(https.request).toBe(original.request);
    expect(https.get).toBe(original.get);
  });

  test("a refresh goes to the same address", async () => {
    process.env.FLOE_OAUTH_BROKER = `http://localhost:${service.port}`;
    const body = { grant_type: "refresh_token", refresh_token: "r1" };
    expect(await (await fetch("https://notion.oauth.raycast.com/refresh-token", post(body))).json()).toEqual({ method: "POST", path: "/v1/floe/oauth/notion/token", body });
  });

  test("a service under a path keeps the path", () => {
    process.env.FLOE_OAUTH_BROKER = "https://service.example/api/";
    expect(brokerTokenURL("https://github.oauth.raycast.com/token")).toBe("https://service.example/api/v1/floe/oauth/github/token");
  });

  test("only the token addresses of the providers the service serves are sent to it", () => {
    process.env.FLOE_OAUTH_BROKER = "https://service.example";
    expect(brokerTokenURL("https://github.oauth.raycast.com/token")).toBe("https://service.example/v1/floe/oauth/github/token");
    for (const address of [
      "https://slack.oauth.raycast.com/token",
      "https://github.oauth.raycast.com/authorize",
      "https://github.oauth.raycast.com/token/more",
      "http://github.oauth.raycast.com/token",
      "https://github.oauth.raycast.com.example/token",
      "https://api.github.com/user",
      "not an address",
    ]) {
      expect(brokerTokenURL(address)).toBeUndefined();
    }
  });

  test("an address that is none sends nothing to it", () => {
    for (const named of ["floe.example.com", "localhost:3000", "", "///"]) {
      process.env.FLOE_OAUTH_BROKER = named;
      expect(brokerTokenURL("https://github.oauth.raycast.com/token")).toBeUndefined();
    }
  });

  test("with no service named a request goes where it was addressed", async () => {
    delete process.env.FLOE_OAUTH_BROKER;
    expect(brokerTokenURL("https://github.oauth.raycast.com/token")).toBeUndefined();
    const asked: unknown[] = [];
    const wrapped = withNodeOptions(async (input: never) => asked.push(input));
    await wrapped("https://github.oauth.raycast.com/token" as never);
    expect(asked).toEqual(["https://github.oauth.raycast.com/token"]);
  });
});
