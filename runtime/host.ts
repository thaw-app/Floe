//
//  host.ts
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

// Extension host. Usage: bun host.ts <extensionDir> <commandName> [argumentsJSON]. The app sends the arguments on the
// host's input instead, with its secrets; the command line carries them only when the host runs without the app.
// Loads one Raycast command, renders it with the custom reconciler, and talks NDJSON with the Swift app.
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import React from "react";
import { ctx, handlePop, handlePopToRoot, handleReply, handleReplyChunk, reserveStdout, send, takeSecrets, type Manifest } from "./bridge";
import { dispatchEvent, render, renderInFull, toError } from "./renderer";
import { NavigationRoot, commandDrewItself, handleToastAction } from "./api/index";
import { bundle, findEntry } from "./build";
import { flushCaches } from "./cache";
import { prepareFolders } from "./folders";
import { withNodeCause } from "./fetch";
import { sendNodeTokenRequestsToBroker, withNodeOptions } from "./compat/network";
import { useNodeExecPath } from "./node";
import { lineSplitter } from "./lines";
import { isRecording, observe } from "./access";

const log = (...parts: unknown[]) =>
  process.stderr.write(parts.map((part) => (typeof part === "string" ? part : Bun.inspect(part))).join(" ") + "\n");
console.log = console.info = console.warn = console.error = console.debug = log;
reserveStdout();

const [extDir, commandName, argumentsJSON] = process.argv.slice(2);
if (!extDir || !commandName) {
  log("usage: bun host.ts <extensionDir> <commandName> [argumentsJSON]");
  process.exit(2);
}

const manifest: Manifest = JSON.parse(fs.readFileSync(path.join(extDir, "package.json"), "utf8"));
const command = manifest.commands?.find((candidate) => candidate.name === commandName);
if (!command) {
  log(`command "${commandName}" not found in ${manifest.name}`);
  process.exit(2);
}

ctx.extDir = path.resolve(extDir);
ctx.commandName = commandName;
ctx.commandMode = command.mode ?? "view";
ctx.launchType = process.env.FLOE_LAUNCH_TYPE === "background" ? "background" : "userInitiated";
takeSecrets();
ctx.manifest = manifest;
ctx.dataPath = path.join(os.homedir(), "Library/Application Support/Floe/Data", manifest.name);
ctx.supportPath = prepareFolders(ctx.dataPath);

function fail(error: unknown, fatal = true) {
  const err = toError(error);
  log(err.stack ?? err.message);
  send({ type: "error", message: err.message, stack: err.stack, fatal });
}
process.on("uncaughtException", (error) => fail(error));
// A rejected promise is usually one failed request, not a dead command.
process.on("unhandledRejection", (error) => fail(error, false));

// Cache writes are deferred, so every orderly way out flushes them first. The app stops a host with
// SIGTERM; the signal is raised again afterwards so the host still dies of it.
process.on("exit", flushCaches);
for (const signal of ["SIGTERM", "SIGINT", "SIGHUP"] as const) {
  process.once(signal, () => {
    flushCaches();
    process.kill(process.pid, signal);
  });
}

process.stdin.on(
  "data",
  lineSplitter((line) => {
    if (!line.trim()) return;
    let message: Record<string, any>;
    try {
      message = JSON.parse(line);
    } catch (error) {
      // The app is the only writer and always sends whole lines; a stray byte is logged and
      // skipped rather than taking the whole command down with it.
      log("unreadable message:", line.slice(0, 200), error);
      return;
    }
    if (message.type === "event") dispatchEvent(message.id, message.prop, message.args ?? []);
    else if (message.type === "pop") handlePop();
    else if (message.type === "popToRoot") handlePopToRoot();
    else if (message.type === "replyChunk") handleReplyChunk(message);
    else if (message.type === "reply") handleReply(message);
    else if (message.type === "fullRender") renderInFull();
    else if (message.type === "toastAction") handleToastAction(message.id, message.which);
    // The app's watchdog: a host stuck in synchronous code cannot answer.
    else if (message.type === "ping") send({ type: "pong" });
  }),
);
process.stdin.on("end", () => process.exit(0));

const launchProps = {
  launchType: ctx.launchType,
  arguments: JSON.parse(ctx.arguments || argumentsJSON || "{}"),
  // What the command that called launchCommand handed on.
  launchContext: process.env.FLOE_LAUNCH_CONTEXT ? JSON.parse(process.env.FLOE_LAUNCH_CONTEXT) : undefined,
  // What was typed, when the command was chosen as a fallback.
  fallbackText: process.env.FLOE_FALLBACK_TEXT,
};

globalThis.fetch = withNodeCause(withNodeOptions(globalThis.fetch));
sendNodeTokenRequestsToBroker();
useNodeExecPath();

try {
  const entry = await bundle(findEntry());
  // From here on it is the extension that reads, writes and calls out. Its own folders are not news.
  const report = observe({
    own: [ctx.extDir, ctx.dataPath, import.meta.dir, fs.realpathSync(os.tmpdir())],
    report: (found) => send({ type: "access", ...found }),
    recording: isRecording(),
  });
  process.on("exit", report);
  const module = await import(entry);
  // A CommonJS bundle (what Raycast installs) arrives as { default: module.exports }, whose own default is the command.
  const exported = module.default;
  const Command = typeof exported === "object" && exported !== null && "default" in exported ? exported.default : exported;
  // memo() and forwardRef() make components that are objects; Raydoom exports memo(Command).
  const isComponent = typeof Command === "function" || (typeof Command === "object" && Command !== null && "$$typeof" in Command);
  if (!isComponent && !commandDrewItself()) throw new Error("command has no default export");
  if (!isComponent) {
    // It drew its view itself, the way commands did before they exported one. Nothing is left to mount.
  } else if (ctx.commandMode === "menu-bar") {
    // No NavigationRoot here; the process stays alive so menu item onAction events can be dispatched.
    render(React.createElement(Command, launchProps));
  } else if (ctx.commandMode === "view") {
    render(React.createElement(NavigationRoot, null, React.createElement(Command, launchProps)));
  } else {
    await Command(launchProps);
    // Give trailing HUD/toast messages a moment to flush before the process goes away.
    setTimeout(() => {
      // A background run is killed as soon as the app reads "exit".
      flushCaches();
      send({ type: "exit" });
      process.exit(0);
    }, 50);
  }
} catch (error) {
  fail(error);
  // A command without a view has no screen to show the error on: the app says it failed once the host is gone.
  if (ctx.commandMode !== "view" && ctx.commandMode !== "menu-bar") setTimeout(() => process.exit(1), 50);
}
