//
//  system.test.ts
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import { afterEach, beforeEach, describe, expect, mock, spyOn, test } from "bun:test";
import { Database } from "bun:sqlite";
import fs from "node:fs";
import path from "node:path";
import React from "react";
import * as api from "../api/index";
import { isLent } from "../api/oauth";
import { ctx, handleReply, handleReplyChunk, takeSecrets } from "../bridge";
import { createLocalStorage } from "../local-storage";
import { installRuntime, resetStage, sent } from "./support";
import { render } from "../renderer";

const runtime = installRuntime("system-tests");

// Stands in for the macOS tools the shim shells out to, so no dialog, clipboard read or Spotlight query happens.
function stubSpawnSync(stdout: string) {
  const spy = spyOn(Bun, "spawnSync").mockImplementation((() => ({ stdout: Buffer.from(stdout) })) as never);
  return { commands: () => spy.mock.calls.map(([command]) => command as unknown as string[]) };
}

beforeEach(() => {
  ctx.preferences = undefined;
});
afterEach(() => {
  mock.restore();
});

describe("toasts and HUD", () => {
  test("showToast sends the toast and returns a handle that updates it", async () => {
    const toast = await api.showToast({ style: api.Toast.Style.Animated, title: "Loading", message: "one moment" });
    toast.title = "Done";
    toast.message = undefined;
    toast.style = api.Toast.Style.Success;
    await toast.hide();

    const [shown, retitled, cleared, restyled, hidden] = sent("toast");
    expect(shown).toEqual({ type: "toast", id: shown.id, style: "animated", title: "Loading", message: "one moment", hidden: false });
    expect(retitled).toMatchObject({ id: shown.id, title: "Done", style: "animated" });
    expect(cleared).not.toHaveProperty("message");
    expect(restyled).toMatchObject({ id: shown.id, style: "success", hidden: false });
    expect(hidden).toMatchObject({ id: shown.id, title: "Done", hidden: true });
    expect([toast.title, toast.message, toast.style]).toEqual(["Done", undefined, "success"]);
  });

  test("showToast still accepts the old (style, title, message) form", async () => {
    await api.showToast(api.Toast.Style.Failure, "Could not load", "offline");
    expect(sent("toast")).toEqual([expect.objectContaining({ style: "failure", title: "Could not load", message: "offline" })]);
  });

  test("a toast defaults to a success style and gets its own id", async () => {
    const first = new api.Toast({});
    const second = new api.Toast({ title: "Second" });
    await first.show();
    await second.show();
    const [one, two] = sent("toast");
    expect(one).toMatchObject({ style: "success", title: "", hidden: false });
    expect(two.id).not.toBe(one.id);
  });

  test("toast actions sync their titles and run when the app reports a click", async () => {
    const calls: string[] = [];
    const toast = new api.Toast({
      title: "Saved",
      primaryAction: { title: "Undo", onAction: () => calls.push("primary") },
      secondaryAction: { title: "Dismiss", onAction: () => calls.push("secondary") },
    });
    await toast.show();
    const shown = sent("toast")[0];
    expect(shown).toMatchObject({ primaryTitle: "Undo", secondaryTitle: "Dismiss" });

    api.handleToastAction(shown.id, "primary");
    api.handleToastAction(shown.id, "secondary");
    api.handleToastAction(-1, "primary");
    expect(calls).toEqual(["primary", "secondary"]);

    toast.primaryAction = { title: "Redo", onAction: () => calls.push("redo") };
    expect(sent("toast").at(-1)).toMatchObject({ id: shown.id, primaryTitle: "Redo" });
    api.handleToastAction(shown.id, "primary");
    expect(calls).toEqual(["primary", "secondary", "redo"]);
  });

  // An extension may pass the Error it caught as the message. As JSON that is {}, which the app reads as no message.
  test("a title or message that is not text is sent as text", async () => {
    const toast = await api.showToast({ style: api.Toast.Style.Failure, title: "Error", message: new Error("model not found") });
    toast.title = 404 as never;
    expect(sent("toast").map(({ title, message }) => [title, message])).toEqual([
      ["Error", "model not found"],
      ["404", "model not found"],
    ]);
  });

  test("changing the options object after creating the toast does not change the toast", async () => {
    const options = { title: "Original" };
    const toast = new api.Toast(options);
    options.title = "Mutated";
    await toast.show();
    expect(sent("toast")[0].title).toBe("Original");
  });

  test("closeMainWindow passes on how the command should be kept", async () => {
    await api.closeMainWindow({ popToRootType: api.PopToRootType.Suspended });
    expect(sent()).toEqual([{ type: "close", popToRootType: "suspended" }]);
  });

  test("showHUD sends the title", async () => {
    await api.showHUD("Copied", { clearRootSearch: true });
    expect(sent()).toEqual([{ type: "hud", title: "Copied" }]);
  });

  // What a command without a view does to report on itself, as the NetBird extension's connect does.
  test("progress, then the window closed, then the result all reach the app in that order", async () => {
    const progress = await api.showToast({ style: api.Toast.Style.Animated, title: "Connecting", message: "Please wait..." });
    await progress.hide();
    await api.closeMainWindow({ clearRootSearch: true });
    await api.showToast({ style: api.Toast.Style.Success, title: "Connected", message: "" });
    const id = sent("toast")[0].id;
    expect(sent()).toEqual([
      { type: "toast", id, style: "animated", title: "Connecting", message: "Please wait...", hidden: false },
      expect.objectContaining({ type: "toast", id, hidden: true }),
      { type: "close" },
      expect.objectContaining({ type: "toast", style: "success", title: "Connected", message: "", hidden: false }),
    ]);
    expect(sent("toast").at(-1)?.id).not.toBe(id);
  });

  // The shape @raycast/utils' showFailureToast gives showToast: the error as the message, and an action to copy it.
  test("a failure toast carries its reason and its action's title", async () => {
    const error = new Error("daemon is not running");
    await api.showToast({
      style: api.Toast.Style.Failure,
      title: "Failed to connect",
      message: error.message,
      primaryAction: { title: "Copy Logs", onAction: () => {} },
    });
    expect(sent()).toEqual([
      expect.objectContaining({ type: "toast", style: "failure", title: "Failed to connect", message: "daemon is not running", primaryTitle: "Copy Logs", hidden: false }),
    ]);
  });
});

describe("confirmAlert", () => {
  const options = (calls: string[]) => ({
    title: "Delete notes?",
    message: "This cannot be undone.",
    primaryAction: { title: "Delete", style: api.Alert.ActionStyle.Destructive, onAction: () => calls.push("confirmed") },
    dismissAction: { title: "Keep", onAction: () => calls.push("dismissed") },
  });

  test("asks the app and resolves true with the primary action when confirmed", async () => {
    const calls: string[] = [];
    const asked = api.confirmAlert(options(calls));
    const [ask] = sent("request");
    expect(ask).toMatchObject({
      method: "alert.confirm",
      params: {
        title: "Delete notes?",
        message: "This cannot be undone.",
        primaryTitle: "Delete",
        primaryStyle: "destructive",
        dismissTitle: "Keep",
      },
    });
    handleReply({ id: ask.id, result: true });
    expect(await asked).toBe(true);
    expect(calls).toEqual(["confirmed"]);
  });

  test("resolves false with the dismiss action when dismissed", async () => {
    const calls: string[] = [];
    const asked = api.confirmAlert(options(calls));
    handleReply({ id: sent("request")[0].id, result: false });
    expect(await asked).toBe(false);
    expect(calls).toEqual(["dismissed"]);
  });

  test("sends the alert's icon to the app", async () => {
    const asked = api.confirmAlert({ title: "Empty the trash?", icon: { source: api.Icon.Trash, tintColor: api.Color.Red } });
    expect(sent("request")[0].params.icon).toEqual({ source: "icon:Trash", tintColor: "color:Red" });
    handleReply({ id: sent("request")[0].id, result: false });
    expect(await asked).toBe(false);
  });

  test("uses OK and Cancel when no actions are given", async () => {
    const asked = api.confirmAlert({ title: "Sure?" });
    expect(sent("request")[0].params).toMatchObject({ primaryTitle: "OK", primaryStyle: "default", dismissTitle: "Cancel" });
    handleReply({ id: sent("request")[0].id, result: true });
    expect(await asked).toBe(true);
  });

  test("rememberUserChoice skips the dialog once confirmed, remembered per title", async () => {
    await api.LocalStorage.clear();
    const first: string[] = [];
    const one = api.confirmAlert({ ...options(first), rememberUserChoice: true });
    await Bun.sleep(0);
    handleReply({ id: sent("request")[0].id, result: true });
    expect(await one).toBe(true);
    expect(first).toEqual(["confirmed"]);

    const second: string[] = [];
    expect(await api.confirmAlert({ ...options(second), rememberUserChoice: true })).toBe(true);
    expect(sent("request")).toHaveLength(1);
    expect(second).toEqual(["confirmed"]);

    const other: string[] = [];
    const third = api.confirmAlert({ ...options(other), title: "Delete other?", rememberUserChoice: true });
    await Bun.sleep(0);
    expect(sent("request")).toHaveLength(2);
    handleReply({ id: sent("request")[1].id, result: false });
    expect(await third).toBe(false);
    expect(other).toEqual(["dismissed"]);
  });

  test("a confirmed action still runs when the remembered choice can't be saved", async () => {
    await api.LocalStorage.clear();
    ctx.storageLocked = true;
    try {
      const calls: string[] = [];
      const asked = api.confirmAlert({ ...options(calls), rememberUserChoice: true });
      await Bun.sleep(0);
      handleReply({ id: sent("request")[0].id, result: true });
      expect(await asked).toBe(true);
      expect(calls).toEqual(["confirmed"]);
    } finally {
      ctx.storageLocked = false;
    }
  });
});

describe("window and system", () => {
  test("window calls each send their message", async () => {
    await api.closeMainWindow({ clearRootSearch: true });
    await api.popToRoot();
    await api.clearSearchBar();
    await api.openExtensionPreferences();
    await api.openCommandPreferences();
    expect(sent().map((message) => message.type)).toEqual(["close", "popToRoot", "clearSearchBar", "openPreferences", "openPreferences"]);
  });

  test("open sends the target with the application as a name, a path, or nothing", async () => {
    await api.open("https://example.com");
    await api.open("/tmp/a.txt", "com.apple.TextEdit");
    await api.open("/tmp/a.txt", { name: "TextEdit" });
    await api.open("/tmp/a.txt", { name: "TextEdit", path: "/Applications/TextEdit.app" });
    expect(sent("open")).toEqual([
      { type: "open", target: "https://example.com" },
      { type: "open", target: "/tmp/a.txt", application: "com.apple.TextEdit" },
      { type: "open", target: "/tmp/a.txt", application: "TextEdit" },
      { type: "open", target: "/tmp/a.txt", application: "/Applications/TextEdit.app" },
    ]);
  });

  test("getApplications parses the Spotlight listing once and reuses it", async () => {
    const tool = stubSpawnSync(
      [
        "/Applications/Safari.app   kMDItemCFBundleIdentifier = com.apple.Safari",
        "/Applications/Odd Tool.app   kMDItemCFBundleIdentifier = (null)",
        "/Applications/Bare.app",
        "",
      ].join("\n"),
    );
    const applications = await api.getApplications();
    expect(applications).toEqual([
      { name: "Safari", path: "/Applications/Safari.app", bundleId: "com.apple.Safari" },
      { name: "Odd Tool", path: "/Applications/Odd Tool.app", bundleId: undefined },
      { name: "Bare", path: "/Applications/Bare.app", bundleId: undefined },
    ]);
    expect(await api.getApplications()).toBe(applications);
    expect(tool.commands()).toHaveLength(1);
    expect(tool.commands()[0][0]).toBe("mdfind");
  });

  test("the apps for a file come from the app", async () => {
    const apps = api.getApplications("/tmp/file.txt");
    const [request] = sent("request");
    expect(request).toMatchObject({ method: "environment.getApplications", params: { path: "/tmp/file.txt" } });
    handleReply({ id: request.id, result: [{ name: "TextEdit", path: "/Applications/TextEdit.app" }] });
    expect(await apps).toEqual([{ name: "TextEdit", path: "/Applications/TextEdit.app" }]);
  });

  test("the default and frontmost application come from the app, Finder when it names none", async () => {
    const frontmost = api.getFrontmostApplication();
    expect(sent("request")[0]).toMatchObject({ method: "environment.frontmostApplication" });
    handleReply({ id: sent("request")[0].id, result: { name: "Ghostty", path: "/Applications/Ghostty.app", bundleId: "com.mitchellh.ghostty" } });
    await expect(frontmost).resolves.toMatchObject({ name: "Ghostty", bundleId: "com.mitchellh.ghostty" });

    const nothing = api.getFrontmostApplication();
    handleReply({ id: sent("request")[1].id, result: null });
    await expect(nothing).resolves.toMatchObject({ name: "Finder" });

    const opener = api.getDefaultApplication("/tmp/file.txt");
    expect(sent("request")[2]).toMatchObject({ method: "environment.getDefaultApplication", params: { path: "/tmp/file.txt" } });
    handleReply({ id: sent("request")[2].id, result: null });
    await expect(opener).resolves.toMatchObject({ name: "Finder", bundleId: "com.apple.finder" });
  });

  test("the selected text and Finder selection come from the app", async () => {
    const text = api.getSelectedText();
    expect(sent("request")[0]).toMatchObject({ method: "selectedText" });
    handleReply({ id: sent("request")[0].id, result: "highlighted" });
    expect(await text).toBe("highlighted");
    const items = api.getSelectedFinderItems();
    handleReply({ id: sent("request")[1].id, error: "No files are selected in the Finder." });
    await expect(items).rejects.toThrow("No files are selected in the Finder.");
  });

  test("launchCommand asks the app to start the command, and rejects with the app's reason", async () => {
    const started = api.launchCommand({ name: "inbox", type: api.LaunchType.Background, context: { unread: 3 } });
    const [request] = sent("request");
    expect(request).toMatchObject({
      method: "command.launch",
      params: { name: "inbox", type: "background", arguments: {}, context: { unread: 3 } },
    });
    handleReply({ id: request.id, result: null });
    expect(await started).toBeUndefined();

    const refused = api.launchCommand({ name: "gone", type: api.LaunchType.UserInitiated, extensionName: "mail" });
    handleReply({ id: sent("request")[1].id, error: "The extension \"mail\" isn't installed" });
    await expect(refused).rejects.toThrow("isn't installed");
  });

  test("updateCommandMetadata sends the subtitle, and null for anything that isn't text", async () => {
    expect(await api.updateCommandMetadata({ subtitle: "3 unread" })).toBeUndefined();
    await api.updateCommandMetadata({ subtitle: null });
    await api.updateCommandMetadata({});
    expect(sent("commandMetadata")).toEqual([
      { type: "commandMetadata", subtitle: "3 unread" },
      { type: "commandMetadata", subtitle: null },
      { type: "commandMetadata", subtitle: null },
    ]);
  });

  test("captureException logs the error", () => {
    const consoleError = spyOn(console, "error").mockImplementation(() => {});
    const error = new Error("captured");
    api.captureException(error);
    expect(consoleError.mock.calls).toEqual([[error]]);
  });
});

describe("Clipboard", () => {
  test("copy sends text from a string, a number, or a content object", async () => {
    await api.Clipboard.copy("plain");
    await api.Clipboard.copy(7);
    await api.Clipboard.copy({ text: "from text" });
    await api.Clipboard.copy({ file: "/tmp/a.png" });
    await api.Clipboard.copy({ html: "<b>bold</b>" });
    await api.Clipboard.copy({});
    expect(sent("copy").map((message) => message.text)).toEqual(["plain", "7", "from text", "", "", ""]);
    expect(sent("copy")[3].file).toBe("/tmp/a.png");
    expect(sent("copy")[4].html).toBe("<b>bold</b>");
  });

  test("paste sends the text to paste", async () => {
    await api.Clipboard.paste("typed");
    await api.Clipboard.paste({ text: "from object" });
    await api.Clipboard.paste({});
    expect(sent().map((message) => message.text)).toEqual(["typed", "from object", ""]);
    expect(sent().every((message) => message.type === "paste")).toBe(true);
  });

  test("clear copies an empty string", async () => {
    await api.Clipboard.clear();
    expect(sent()).toEqual([{ type: "copy", text: "" }]);
  });

  test("read asks the app for text, HTML and file", async () => {
    const read = api.Clipboard.read();
    expect(sent("request")[0]).toMatchObject({ method: "clipboard.read" });
    handleReply({ id: sent("request")[0].id, result: { text: "on the clipboard", html: "<p>on</p>" } });
    expect(await read).toEqual({ text: "on the clipboard", html: "<p>on</p>" });
  });

  // An extension reads the copy before the last one, or the last six, by their offsets.
  test("read and readText name the older copy they want by its offset, and nothing for the current one", async () => {
    void api.Clipboard.read();
    void api.Clipboard.readText({ offset: 0 });
    void api.Clipboard.read({ offset: 1 });
    void api.Clipboard.readText({ offset: 5 });
    expect(sent("request").map(({ method, params }) => [method, params])).toEqual([
      ["clipboard.read", {}],
      ["clipboard.read", {}],
      ["clipboard.read", { offset: 1 }],
      ["clipboard.read", { offset: 5 }],
    ]);
    for (const { id } of sent("request")) handleReply({ id, result: { text: "" } });
  });

  test("an empty clipboard reads as undefined text", async () => {
    const text = api.Clipboard.readText();
    handleReply({ id: sent("request")[0].id, result: { text: "" } });
    expect(await text).toBeUndefined();
  });
});

describe("LocalStorage", () => {
  test("stores, lists, removes and clears values, keeping their types", async () => {
    await api.LocalStorage.clear();
    expect(await api.LocalStorage.getItem("missing")).toBeUndefined();

    await api.LocalStorage.setItem("name", "Ada");
    await api.LocalStorage.setItem("count", 3);
    await api.LocalStorage.setItem("enabled", true);
    expect(await api.LocalStorage.getItem("name")).toBe("Ada");
    expect(await api.LocalStorage.getItem<number>("count")).toBe(3);
    expect(await api.LocalStorage.allItems()).toEqual({ name: "Ada", count: 3, enabled: true });

    await api.LocalStorage.removeItem("count");
    expect(await api.LocalStorage.allItems()).toEqual({ name: "Ada", enabled: true });

    await api.LocalStorage.clear();
    expect(await api.LocalStorage.allItems()).toEqual({});
  });

  test("keeps its values in the extension's support folder", async () => {
    await api.LocalStorage.setItem("kept", "yes");
    const database = new Database(path.join(runtime.dataPath, "local-storage.sqlite"), { readonly: true });
    try {
      expect(JSON.parse((database.prepare("select value from items where key = 'kept'").get() as { value: string }).value)).toBe("yes");
    } finally {
      database.close();
    }
  });

  test("a former file that cannot be read is moved aside, and the database keeps what it has", async () => {
    fs.writeFileSync(path.join(runtime.dataPath, "local-storage.json"), "{not json");
    const opened = createLocalStorage(() => path.join(runtime.dataPath, "local-storage.sqlite"));
    expect(await opened.getItem("kept")).toBe("yes");
    await opened.setItem("fresh", "start");
    expect(await opened.getItem("fresh")).toBe("start");
    const aside = fs.readdirSync(runtime.dataPath).filter((name) => name.includes(".unreadable-"));
    expect(aside).toHaveLength(1);
  });
});

describe("Cache", () => {
  test("stores strings and reports what it holds", () => {
    const cache = new api.Cache({ namespace: "basic" });
    expect(cache.isEmpty).toBe(true);
    cache.set("token", "abc");
    expect(cache.isEmpty).toBe(false);
    expect(cache.has("token")).toBe(true);
    expect(cache.get("token")).toBe("abc");
    expect(cache.has("other")).toBe(false);
    expect(cache.get("other")).toBeUndefined();

    expect(cache.remove("token")).toBe(true);
    expect(cache.remove("token")).toBe(false);
    cache.set("a", "1");
    cache.clear();
    expect(cache.isEmpty).toBe(true);
  });

  test("persists per namespace across instances", () => {
    new api.Cache({ namespace: "persisted" }).set("key", "value");
    expect(new api.Cache({ namespace: "persisted" }).get("key")).toBe("value");
    expect(new api.Cache({ namespace: "elsewhere" }).has("key")).toBe(false);
    expect(new api.Cache().has("key")).toBe(false);
    expect(fs.existsSync(path.join(runtime.dataPath, "cache", "persisted.json"))).toBe(true);
  });

  test("its methods work when passed around unbound", () => {
    const { set, get, has, remove, clear, subscribe } = new api.Cache({ namespace: "unbound" });
    const seen: unknown[][] = [];
    subscribe((key, data) => seen.push([key, data]));
    set("key", "value");
    expect(get("key")).toBe("value");
    expect(has("key")).toBe(true);
    expect(remove("key")).toBe(true);
    clear();
    expect(seen).toEqual([
      ["key", "value"],
      ["key", undefined],
      [undefined, undefined],
    ]);
  });

  test("tells subscribers about changes until they unsubscribe", () => {
    const cache = new api.Cache({ namespace: "subscribers" });
    const first: unknown[] = [];
    const second: unknown[] = [];
    const unsubscribe = cache.subscribe((key) => first.push(key));
    cache.subscribe((key) => second.push(key));
    cache.set("a", "1");
    unsubscribe();
    cache.set("b", "2");
    expect(first).toEqual(["a"]);
    expect(second).toEqual(["a", "b"]);
  });
});

describe("getPreferenceValues", () => {
  const manifest = {
    name: "system-tests",
    preferences: [{ name: "greeting", default: "Hello" }, { name: "token" }, { name: "shout", default: false }],
    commands: [{ name: "main", preferences: [{ name: "limit", default: 10 }] }, { name: "other", preferences: [{ name: "unrelated", default: 1 }] }],
  };
  const preferencesFile = () => path.join(runtime.dataPath, "preferences.json");
  beforeEach(() => {
    ctx.manifest = manifest;
    fs.rmSync(preferencesFile(), { force: true });
  });

  /// What the app writes as the host's first line of input.
  const fromApp = (secrets: Record<string, unknown>) => {
    process.env.FLOE_SECRETS = "input";
    takeSecrets(() => JSON.stringify({ type: "secrets", ...secrets }));
  };

  test("uses what the app passes on the host's input, ignoring the manifest", () => {
    fromApp({ preferences: JSON.stringify({ greeting: "Hi", token: "secret" }) });
    expect(api.getPreferenceValues()).toEqual({ greeting: "Hi", token: "secret" });
  });

  test("nothing secret is read from or left in the environment, where another program could read it", () => {
    process.env.FLOE_PREFERENCES = JSON.stringify({ token: "from the environment" });
    fromApp({ preferences: JSON.stringify({ token: "secret" }), storageKey: Buffer.alloc(32, 1).toString("base64") });
    expect(api.getPreferenceValues()).toEqual({ token: "secret" });
    expect(process.env.FLOE_SECRETS).toBeUndefined();
    expect(ctx.storageKey?.length).toBe(32);
    delete process.env.FLOE_PREFERENCES;
  });

  test("the command's arguments come with the secrets, and are gone once taken without the app", () => {
    fromApp({ arguments: JSON.stringify({ password: "hunter2" }) });
    expect(ctx.arguments).toBe(JSON.stringify({ password: "hunter2" }));
    takeSecrets(() => {
      throw new Error("without the app nothing is read from the input");
    });
    expect(ctx.arguments).toBeUndefined();
  });

  test("only a 32-byte storage key is taken, and a key the app could not read locks the storage", () => {
    fromApp({ storageKey: Buffer.alloc(16, 1).toString("base64") });
    expect(ctx.storageKey).toBeUndefined();
    expect(ctx.storageLocked).toBe(false);
    fromApp({ storageLocked: true });
    expect(ctx.storageLocked).toBe(true);
  });

  test("a secrets line that does not read locks the storage, so nothing is written plainly", () => {
    process.env.FLOE_SECRETS = "input";
    takeSecrets(() => "{cut off");
    expect(ctx.storageLocked).toBe(true);
    expect(ctx.storageKey).toBeUndefined();
  });

  test("taking the secrets again without the app clears what was passed before", () => {
    ctx.preferences = JSON.stringify({ greeting: "Hi" });
    ctx.storageKey = Buffer.alloc(32, 1);
    takeSecrets(() => {
      throw new Error("without the app nothing is read from the input");
    });
    expect(ctx.storageKey).toBeUndefined();
    expect(api.getPreferenceValues()).toEqual({ greeting: "Hello", shout: false, limit: 10 });
  });

  test("the host reads only its first line, so the messages after it arrive whole", () => {
    const script = `
      import { ctx, takeSecrets } from ${JSON.stringify(path.join(import.meta.dir, "../bridge.ts"))};
      takeSecrets();
      let rest = "";
      process.stdin.on("data", (chunk) => (rest += chunk));
      process.stdin.on("end", () => console.log(JSON.stringify({ preferences: ctx.preferences, rest })));
    `;
    const child = Bun.spawnSync(["bun", "-e", script], {
      env: { ...process.env, FLOE_SECRETS: "input" },
      stdin: Buffer.from(JSON.stringify({ type: "secrets", preferences: "{\"token\":\"secret\"}" }) + "\n" + '{"type":"ping"}\n'),
    });
    expect(JSON.parse(child.stdout.toString())).toEqual({ preferences: '{"token":"secret"}', rest: '{"type":"ping"}\n' });
  });

  test("without the app, falls back to the defaults of the extension and the running command", () => {
    expect(api.getPreferenceValues()).toEqual({ greeting: "Hello", shout: false, limit: 10 });
  });

  test("values in preferences.json override the defaults", () => {
    fs.writeFileSync(preferencesFile(), JSON.stringify({ greeting: "Hola", token: "from file" }));
    expect(api.getPreferenceValues()).toEqual({ greeting: "Hola", shout: false, limit: 10, token: "from file" });
  });

  test("a manifest without preferences gives an empty object", () => {
    ctx.manifest = { name: "bare" };
    expect(api.getPreferenceValues()).toEqual({});
  });

  test("the deprecated preferences object reads the same values lazily", () => {
    expect(api.preferences.greeting).toEqual({ value: "Hello" });
    ctx.preferences = JSON.stringify({ greeting: "Hi" });
    expect(api.preferences.greeting.value).toBe("Hi");
    expect(api.preferences.missing).toEqual({ value: undefined });
  });
});

describe("AI", () => {
  let savedAI: string | undefined;
  beforeEach(() => {
    savedAI = process.env.FLOE_AI;
  });
  afterEach(() => {
    if (savedAI === undefined) delete process.env.FLOE_AI;
    else process.env.FLOE_AI = savedAI;
  });

  test("ask sends the prompt to the app and resolves with its reply", async () => {
    const answer = api.AI.ask("why?", { model: api.AI.Model.Anthropic_Claude_Sonnet });
    const chunks: string[] = [];
    answer.on("data", (text) => chunks.push(text));
    answer.on("end", () => chunks.push("never"));
    const [request] = sent("request");
    expect(request).toMatchObject({ method: "ai.ask", params: { prompt: "why?", model: "Anthropic_Claude_Sonnet" } });
    handleReply({ id: request.id, result: "because" });
    expect(await answer).toBe("because");
    expect(chunks).toEqual(["because"]);
  });

  test("an answer that streams fires data per piece, and not again when it is whole", async () => {
    const answer = api.AI.ask("why?");
    const chunks: string[] = [];
    answer.on("data", (text) => chunks.push(text));
    const { id } = sent("request")[0];
    handleReplyChunk({ id, chunk: "be" });
    handleReplyChunk({ id, chunk: "cause" });
    handleReplyChunk({ id: -1, chunk: "stray" });
    handleReply({ id, result: "because" });
    expect(await answer).toBe("because");
    expect(chunks).toEqual(["be", "cause"]);
  });

  test("ask rejects with what the app said went wrong", async () => {
    const answer = api.AI.ask("why?");
    handleReply({ id: sent("request")[0].id, error: "not signed in" });
    await expect(answer).rejects.toThrow("not signed in");
  });

  test("aborting an ask tells the app to stop and rejects", async () => {
    const controller = new AbortController();
    const answer = api.AI.ask("why?", { signal: controller.signal });
    const { id } = sent("request")[0];
    controller.abort();
    await expect(answer).rejects.toThrow("aborted");
    expect(sent("cancelRequest")).toEqual([{ type: "cancelRequest", id }]);
    // A reply that was already on its way finds nobody waiting.
    handleReply({ id, result: "too late" });
  });

  test("an ask whose signal is already aborted is never sent", async () => {
    await expect(api.AI.ask("why?", { signal: AbortSignal.abort() })).rejects.toThrow("aborted");
    expect(sent("request")).toEqual([]);
  });

  test("model names are their own keys", () => {
    expect(api.AI.Model.OpenAI_GPT4o).toBe("OpenAI_GPT4o");
    expect((api.AI.Model as Record<symbol, unknown>)[Symbol.iterator]).toBeUndefined();
  });

  test("an installed extension is not in development, so it does not show its sample data", () => {
    delete process.env.FLOE_DEVELOPMENT;
    expect(api.environment.isDevelopment).toBe(false);
    process.env.FLOE_DEVELOPMENT = "1";
    expect(api.environment.isDevelopment).toBe(true);
    delete process.env.FLOE_DEVELOPMENT;
  });

  test("the appearance is the one the app passes, and dark when it passes none", () => {
    delete process.env.FLOE_APPEARANCE;
    expect([api.environment.appearance, api.environment.theme]).toEqual(["dark", "dark"]);
    process.env.FLOE_APPEARANCE = "light";
    expect([api.environment.appearance, api.environment.theme]).toEqual(["light", "light"]);
    delete process.env.FLOE_APPEARANCE;
  });

  test("extensions can use AI when the app found a tool for it", () => {
    delete process.env.FLOE_AI;
    expect(api.environment.canAccess(api.AI)).toBe(false);
    process.env.FLOE_AI = "1";
    expect(api.environment.canAccess(api.AI)).toBe(true);
    expect(api.environment.canAccess(api.OAuth)).toBe(false);
  });

  // An extension that asks before it reads the selection or the clipboard gives up on a no.
  test("extensions can use the selection and the clipboard, which the app answers", () => {
    delete process.env.FLOE_AI;
    expect([api.getSelectedText, api.getSelectedFinderItems, api.Clipboard].map(api.environment.canAccess)).toEqual([true, true, true]);
    expect(api.environment.canAccess("AI")).toBe(false);
    process.env.FLOE_AI = "1";
    expect(api.environment.canAccess("AI")).toBe(true);
  });
});

describe("what Raycast exports", () => {
  // Every value @raycast/api 1.103.10 exports, read from its type declarations. A command that imports a name
  // missing here stops before it runs, as Proton Pass did on BrowserExtension.
  const exported = [
    "AI", "Action", "ActionPanel", "ActionPanelItem", "ActionPanelSection", "ActionPanelSubmenu", "Alert",
    "AlertActionStyle", "BrowserExtension", "Cache", "Clipboard", "Color", "CopyToClipboardAction", "Detail", "Form",
    "FormCheckbox", "FormDatePicker", "FormDropdown", "FormDropdownItem", "FormDropdownSection", "FormSeparator",
    "FormTagPicker", "FormTagPickerItem", "FormTextArea", "FormTextField", "Grid", "Icon", "Image", "ImageMask",
    "Keyboard", "LaunchType", "List", "ListItem", "ListSection", "LocalStorage", "MenuBarExtra", "OAuth",
    "OpenAction", "OpenInBrowserAction", "OpenWithAction", "PasteAction", "PopToRootType", "PushAction",
    "ShowInFinderAction", "SubmitFormAction", "Toast", "ToastStyle", "Tool", "TrashAction", "WindowManagement",
    "allLocalStorageItems", "captureException", "clearClipboard", "clearLocalStorage", "clearSearchBar",
    "closeMainWindow", "confirmAlert", "copyTextToClipboard", "environment", "getApplications",
    "getDefaultApplication", "getFrontmostApplication", "getLocalStorageItem", "getPreferenceValues",
    "getSelectedFinderItems", "getSelectedText", "launchCommand", "open", "openCommandPreferences",
    "openExtensionPreferences", "pasteText", "popToRoot", "preferences", "randomId", "removeLocalStorageItem",
    "render", "setLocalStorageItem", "showHUD", "showInFinder", "showToast", "specialKeys", "trash", "unstable_AI",
    "updateCommandMetadata", "useActionPanel", "useId", "useNavigation", "useUnstableAI",
  ];

  test("every name can be imported", () => {
    expect(exported.filter((name) => !(name in api))).toEqual([]);
  });

  test("the deprecated names still answer", () => {
    expect(api.unstable_AI).toBe(api.AI);
    expect(api.useUnstableAI()).toBeUndefined();
    expect(api.randomId()).not.toBe(api.randomId());
    expect(api.specialKeys.arrowUp).toBe("arrowUp");
    expect(Object.keys(api.specialKeys)).toHaveLength(16);
    expect(typeof api.useActionPanel().update).toBe("function");
  });
});

describe("environment", () => {
  test("reflects the running extension and command", () => {
    ctx.manifest = { name: "weather", author: "ada", owner: "team" };
    expect(api.environment.extensionName).toBe("weather");
    expect(api.environment.commandName).toBe("main");
    expect(api.environment.commandMode).toBe("view");
    expect(api.environment.supportPath).toBe(runtime.supportPath);
    expect(api.environment.assetsPath).toBe(path.join(ctx.extDir, "assets"));
    expect(api.environment.ownerOrAuthorName).toBe("team");
    expect(api.environment.launchType).toBe(api.LaunchType.UserInitiated);
  });

  test("falls back from owner to author to an empty name", () => {
    ctx.manifest = { name: "weather", author: "ada" };
    expect(api.environment.ownerOrAuthorName).toBe("ada");
    ctx.manifest = { name: "weather" };
    expect(api.environment.ownerOrAuthorName).toBe("");
  });
});

describe("constants", () => {
  test("Icon and Color turn any name into a tagged string", () => {
    expect(api.Icon.MagnifyingGlass).toBe("icon:MagnifyingGlass");
    expect(api.Icon.SomethingRaycastAddsLater).toBe("icon:SomethingRaycastAddsLater");
    expect(api.Color.Red).toBe("color:Red");
    expect(api.Color.SecondaryText).toBe("color:SecondaryText");
    expect((api.Icon as Record<symbol, unknown>)[Symbol.iterator]).toBeUndefined();
    expect(JSON.stringify({ icon: api.Icon.Star })).toBe('{"icon":"icon:Star"}');
  });

  // An icon or color picker is built from Object.keys(Icon).
  test("Icon and Color list the names Raycast has", () => {
    expect(Object.keys(api.Icon)).toHaveLength(478);
    expect(Object.entries(api.Icon)).toContainEqual(["Number07", "icon:Number07"]);
    expect("XMarkCircle" in api.Icon).toBe(true);
    expect("SomethingRaycastAddsLater" in api.Icon).toBe(false);
    expect(Object.keys(api.Color)).toEqual(["Blue", "Green", "Magenta", "Orange", "Purple", "Red", "Yellow", "PrimaryText", "SecondaryText"]);
    expect(Object.values(api.Color)).toContain("color:SecondaryText");
  });

  test("isFullDay tells a day from a time by local midnight, on the form's picker and the action's", () => {
    for (const isFullDay of [api.Form.DatePicker.isFullDay, api.Action.PickDate.isFullDay]) {
      expect(isFullDay(new Date(2026, 9, 13))).toBe(true);
      expect(isFullDay(new Date(2026, 9, 13, 9, 30))).toBe(false);
      expect(isFullDay(null)).toBe(false);
      expect(isFullDay()).toBe(false);
    }
  });

  test("the enums extensions compare against have Raycast's values", () => {
    expect(api.Image.Mask).toEqual({ Circle: "circle", RoundedRectangle: "roundedRectangle" });
    expect(api.Alert.ActionStyle.Destructive).toBe("destructive");
    expect(api.PopToRootType.Immediate).toBe("immediate");
    expect(api.LaunchType.Background).toBe("background");
    expect(api.OAuth.RedirectMethod.Web).toBe("web");
    expect(api.Keyboard.Shortcut.Common.Copy).toEqual({ modifiers: ["cmd", "shift"], key: "c" });
    expect(api.Keyboard.Shortcut.Common.Refresh).toEqual({ modifiers: ["cmd"], key: "r" });
    expect(api.Keyboard.Shortcut.Common.Save).toEqual({ modifiers: ["cmd"], key: "s" });
  });
});

describe("OAuth while sign-in is parked", () => {
  const password = (name: string, title?: string) => ({ name, title, type: "password" });

  test("creating a client works, so an extension that also takes a token can load", async () => {
    const client = new api.OAuth.PKCEClient({ providerName: "Google" });
    expect(await client.getTokens()).toBeUndefined();
    expect(await client.removeTokens()).toBeUndefined();
    expect(sent("request")).toEqual([]);
  });

  test("GitHub's tokens are asked of the app, which may lend the GitHub CLI's sign-in", async () => {
    const client = new api.OAuth.PKCEClient({ providerName: "GitHub", providerId: "github" });
    const lent = client.getTokens();
    handleReply({ id: sent("request")[0].id, result: { accessToken: "gho_lent", scope: "repo", updatedAt: "2026-10-08T00:00:00.000Z" } });
    const tokens = await lent;
    expect(tokens?.accessToken).toBe("gho_lent");
    expect(tokens?.isExpired()).toBe(false);

    const declined = client.getTokens();
    handleReply({ id: sent("request")[1].id, result: null });
    expect(await declined).toBeUndefined();

    const removed = client.removeTokens();
    handleReply({ id: sent("request")[2].id, result: null });
    await removed;
    expect(sent("request").map((message) => [message.method, message.params.providerId])).toEqual([
      ["oauth.getTokens", "github"],
      ["oauth.getTokens", "github"],
      ["oauth.removeTokens", "github"],
    ]);
  });

  test("GitLab's tokens are asked of the app too, which may lend the GitLab CLI's sign-in", async () => {
    const client = new api.OAuth.PKCEClient({ providerName: "GitLab", providerId: "gitlab" });
    const lent = client.getTokens();
    handleReply({ id: sent("request")[0].id, result: { accessToken: "glpat-lent", updatedAt: "2026-10-08T00:00:00.000Z" } });
    expect((await lent)?.accessToken).toBe("glpat-lent");
    const removed = client.removeTokens();
    handleReply({ id: sent("request")[1].id, result: null });
    await removed;
    expect(sent("request").map((message) => [message.method, message.params.providerId])).toEqual([
      ["oauth.getTokens", "gitlab"],
      ["oauth.removeTokens", "gitlab"],
    ]);
  });

  test("only GitHub and GitLab are lent, by their id or their name", () => {
    expect(["github", "GitHub", " GITHUB ", "gitlab", "GitLab", " GITLAB "].map((name) => isLent(name))).toEqual([true, true, true, true, true, true]);
    const others = ["github-enterprise", "gitlab-self-hosted", "Google", "toString", "constructor", "", undefined];
    expect(others.map((name) => isLent(name))).toEqual(others.map(() => false));
  });

  test("starting a sign-in fails and names the token preference to use instead", async () => {
    ctx.manifest = { name: "github", preferences: [password("personalAccessToken", "Personal Access Token")] };
    const client = new api.OAuth.PKCEClient({ providerName: "GitHub" });
    const message = `Floe signs in to GitHub with the GitHub CLI. Install it, run "gh auth login", and allow it when Floe asks. Or add "Personal Access Token" in this extension's preferences.`;
    await expect(client.authorizationRequest({ endpoint: "https://example.com", clientId: "cid", scope: "repo" })).rejects.toThrow(message);
    await expect(client.authorize({ url: "https://example.com" })).rejects.toThrow(message);
    await expect(client.setTokens({ accessToken: "abc" })).rejects.toThrow(message);
    expect(sent("request")).toEqual([]);
  });

  test("the message names the tool of the provider that is lent", async () => {
    ctx.manifest = { name: "gitlab", preferences: [password("token", "API Token")] };
    const gitlab = new api.OAuth.PKCEClient({ providerName: "GitLab" });
    const message = `Floe signs in to GitLab with the GitLab CLI. Install it, run "glab auth login", and allow it when Floe asks. Or add "API Token" in this extension's preferences.`;
    await expect(gitlab.authorize({ url: "https://example.com" })).rejects.toThrow(message);
    await expect(gitlab.setTokens({ accessToken: "abc" })).rejects.toThrow(message);
    // Another extension, as far as the sign-in it remembers failing is concerned.
    ctx.signInFailure = undefined;
    ctx.manifest = { name: "gitlab", preferences: [] };
    const bare = `Floe signs in to GitLab with the GitLab CLI. Install it, run "glab auth login", and allow it when Floe asks.`;
    await expect(gitlab.authorize({ url: "https://example.com" })).rejects.toThrow(new Error(bare));
    expect(sent("request")).toEqual([]);
  });

  test("the token preference is the secret one whose name says so, wherever it is declared", async () => {
    const client = new api.OAuth.PKCEClient();
    ctx.manifest = {
      name: "notes",
      preferences: [password("passphrase"), { name: "workspace", type: "textfield" }],
      commands: [{ name: "main", preferences: [password("apiKey")] }],
    };
    await expect(client.authorize({ url: "https://example.com" })).rejects.toThrow(`Floe can't sign in yet. Add "apiKey" in`);
    // Another extension, as far as the sign-in it remembers failing is concerned.
    ctx.signInFailure = undefined;
    ctx.manifest = { name: "notes", preferences: [password("passphrase")] };
    await expect(client.authorize({ url: "https://example.com" })).rejects.toThrow(`Add "passphrase" in`);
    // Another extension, as far as the sign-in it remembers failing is concerned.
    ctx.signInFailure = undefined;
    ctx.manifest = { name: "notes", preferences: [{ name: "apiToken", title: "API Token", type: "textfield" }] };
    await expect(client.authorize({ url: "https://example.com" })).rejects.toThrow(`Add "API Token" in`);
  });

  test("a sign-in that a token preference can stand in for asks the app to show that preference", async () => {
    ctx.manifest = { name: "notion", preferences: [password("notion_token", "Internal Integration Secret")] };
    await expect(new api.OAuth.PKCEClient({ providerName: "Notion" }).authorize({ url: "https://example.com" })).rejects.toThrow("Floe can't sign in to Notion yet.");
    expect(sent("signIn")).toEqual([{ type: "signIn", preference: "notion_token", provider: "Notion" }]);
  });

  test("a lent provider and an extension with no token preference ask for none", async () => {
    ctx.manifest = { name: "github", preferences: [password("personalAccessToken")] };
    await expect(new api.OAuth.PKCEClient({ providerName: "GitHub" }).authorize({ url: "https://example.com" })).rejects.toThrow();
    ctx.manifest = { name: "calendar", preferences: [{ name: "weekStart", type: "dropdown" }] };
    await expect(new api.OAuth.PKCEClient({ providerName: "Google" }).authorize({ url: "https://example.com" })).rejects.toThrow();
    expect(sent("signIn")).toEqual([]);
  });

  test("without a token preference the message says there is none", async () => {
    ctx.manifest = { name: "calendar", preferences: [{ name: "weekStart", type: "dropdown" }] };
    const client = new api.OAuth.PKCEClient({ providerName: "Google" });
    await expect(client.authorize({ url: "https://example.com" })).rejects.toThrow("Floe can't sign in to Google yet. This extension has no token preference to use instead.");
  });
});

describe("OAuth with sign-in on", () => {
  const clientOptions = { redirectMethod: api.OAuth.RedirectMethod.Web, providerName: "GitHub", providerId: "github" };

  beforeEach(() => {
    process.env.FLOE_OAUTH = "1";
  });
  afterEach(() => {
    delete process.env.FLOE_OAUTH;
  });

  test("authorizationRequest redirects through Raycast's page with an S256 challenge", async () => {
    ctx.manifest = { name: "github" };
    const request = await new api.OAuth.PKCEClient(clientOptions).authorizationRequest({
      endpoint: "https://github.com/login/oauth/authorize",
      clientId: "cid",
      scope: "repo",
    });
    expect(request.redirectURI).toBe("https://raycast.com/redirect?packageName=Extension");
    const url = new URL(request.toURL());
    expect(url.searchParams.get("redirect_uri")).toBe("https://raycast.com/redirect?packageName=Extension");
    expect(url.searchParams.get("code_challenge")).toBe(request.codeChallenge);
    expect(url.searchParams.get("code_challenge_method")).toBe("S256");
    expect(url.searchParams.get("state")).toBe(request.state);
  });

  test("the state names Floe's scheme the way Raycast's redirect page reads it, and differs every time", async () => {
    ctx.manifest = { name: "notion" };
    const client = new api.OAuth.PKCEClient({ redirectMethod: api.OAuth.RedirectMethod.Web, providerName: "Notion" });
    const options = { endpoint: "https://example.com/auth", clientId: "c", scope: "s" };
    const [first, second] = [await client.authorizationRequest(options), await client.authorizationRequest(options)];
    expect(first.state).toMatch(/^[A-Za-z0-9_-]+$/);
    const read = JSON.parse(Buffer.from(first.state, "base64url").toString());
    expect(read).toEqual({ scheme: "floe", id: read.id, providerName: "Notion" });
    expect(read.id).toHaveLength(32);
    expect(second.state).not.toBe(first.state);
  });

  // withAccessToken drops a rejected sign-in and asks again on React's next try: one cancel started a hundred sign-ins.
  test("a cancelled sign-in inside use() opens the browser once, and the view says it was cancelled", async () => {
    const client = new api.OAuth.PKCEClient({ redirectMethod: api.OAuth.RedirectMethod.Web, providerName: "Logbook" });
    let cached: Promise<string> | null = null;
    const authorize = () =>
      (cached ??= client
        .authorizationRequest({ endpoint: "https://example.com/auth", clientId: "c", scope: "s" })
        .then((request) => client.authorize(request))
        .then((answer) => answer.authorizationCode)
        .catch((error) => {
          cached = null;
          throw error;
        }));
    function Wrapped() {
      return React.createElement(api.Detail, { markdown: React.use(authorize()) });
    }
    // A root of its own: the view's error ends the root it is in.
    render(React.createElement(Wrapped));
    const answered = new Set<number>();
    try {
      for (let round = 0; round < 50; round++) {
        for (const ask of sent("request").filter((message) => message.method === "oauth.authorize" && !answered.has(message.id))) {
          answered.add(ask.id);
          handleReply({ id: ask.id, error: "Sign-in was cancelled." });
        }
        await new Promise((resolve) => setTimeout(resolve, 2));
      }

      expect(answered.size).toBe(1);
      expect(sent("error").map((error) => error.message)).toContain("Sign-in was cancelled.");
    } finally {
      resetStage();
    }
  });

  // Google's installed-app clients, which Gmail and Google Tasks use, return to com.raycast:/oauth.
  test("an app redirect names Raycast's app address, which the app opens in Floe while the sign-in waits", async () => {
    ctx.manifest = { name: "gmail" };
    const options = { endpoint: "https://accounts.google.com/o/oauth2/v2/auth", clientId: "c", scope: "s" };
    const addresses = { [api.OAuth.RedirectMethod.App]: "raycast://oauth?package_name=Extension", [api.OAuth.RedirectMethod.AppURI]: "com.raycast:/oauth?package_name=Extension" };
    for (const [redirectMethod, address] of Object.entries(addresses)) {
      const client = new api.OAuth.PKCEClient({ redirectMethod: redirectMethod as "app", providerName: "Google" });
      const request = await client.authorizationRequest(options);
      expect(new URL(request.toURL()).searchParams.get("redirect_uri")).toBe(address);

      const authorized = client.authorize(request);
      const ask = sent("request").at(-1);
      handleReply({ id: ask.id, result: { url: `${address}&code=granted&state=${request.state}` } });
      expect(await authorized).toEqual({ authorizationCode: "granted" });
    }
    expect(sent("signIn")).toEqual([]);
  });

  test("custom web URLs send and validate the state embedded in the URL", async () => {
    const client = new api.OAuth.PKCEClient(clientOptions);
    const request = await client.authorizationRequest({ endpoint: "https://example.com/auth", clientId: "c", scope: "s" });
    const authorized = client.authorize({ url: request.toURL() });
    const [message] = sent("request");
    expect(message.params.state).toBe(request.state);
    handleReply({ id: message.id, result: { url: `floe://oauth?code=abc&state=${request.state}` } });
    await expect(authorized).resolves.toEqual({ authorizationCode: "abc" });
  });

  test("a custom URL callback with a different state is rejected", async () => {
    const client = new api.OAuth.PKCEClient(clientOptions);
    const authorized = client.authorize({ url: "https://example.com/auth?state=expected" });
    const [message] = sent("request");
    handleReply({ id: message.id, result: { url: "floe://oauth?code=abc&state=wrong" } });
    await expect(authorized).rejects.toThrow("OAuth state mismatch");
  });

  test("a custom URL without state fails before opening the browser", async () => {
    const client = new api.OAuth.PKCEClient(clientOptions);
    await expect(client.authorize({ url: "https://example.com/auth" })).rejects.toThrow("OAuth authorization URL has no state");
    expect(sent("request")).toEqual([]);
  });

  test("authorize resolves the code from the app's callback", async () => {
    ctx.manifest = { name: "github" };
    const client = new api.OAuth.PKCEClient(clientOptions);
    const request = await client.authorizationRequest({ endpoint: "https://example.com/auth", clientId: "c", scope: "s" });
    const authorized = client.authorize(request);
    const [sentRequest] = sent("request");
    expect(sentRequest).toMatchObject({ method: "oauth.authorize", params: { providerName: "GitHub", state: request.state } });
    handleReply({ id: sentRequest.id, result: { url: `floe://oauth?code=abc&package_name=Extension&state=${request.state}` } });
    await expect(authorized).resolves.toEqual({ authorizationCode: "abc" });
  });

  test("a sign-in addressed to Raycast's service opens Floe's for the providers it serves, and its return is read the same", async () => {
    process.env.FLOE_OAUTH_BROKER = "http://localhost:3000/";
    try {
      for (const provider of ["github", "linear", "notion"]) {
        const client = new api.OAuth.PKCEClient(clientOptions);
        const request = await client.authorizationRequest({ endpoint: `https://${provider}.oauth.raycast.com/authorize`, clientId: "c", scope: "s" });
        const authorized = client.authorize(request);
        const ask = sent("request").at(-1);
        const opened = new URL(ask.params.url);
        expect(`${opened.origin}${opened.pathname}`).toBe(`http://localhost:3000/v1/floe/oauth/${provider}/authorize`);
        expect(Object.fromEntries(opened.searchParams)).toEqual({ state: request.state, code_challenge: request.codeChallenge });
        expect(ask.params.state).toBe(request.state);
        handleReply({ id: ask.id, result: { url: `floe://oauth/callback?code=granted&state=${request.state}` } });
        expect(await authorized).toEqual({ authorizationCode: "granted" });
      }
    } finally {
      delete process.env.FLOE_OAUTH_BROKER;
    }
  });

  test("a sign-in is opened as it was written for any other provider, and for every one while no service is named", async () => {
    const opens = async (endpoint: string) => {
      const client = new api.OAuth.PKCEClient(clientOptions);
      const request = await client.authorizationRequest({ endpoint, clientId: "c", scope: "s" });
      const authorized = client.authorize(request);
      const ask = sent("request").at(-1);
      handleReply({ id: ask.id, result: { url: `floe://oauth?code=abc&state=${request.state}` } });
      await authorized;
      return [ask.params.url, request.toURL()];
    };
    delete process.env.FLOE_OAUTH_BROKER;
    const [unnamed, written] = await opens("https://github.oauth.raycast.com/authorize");
    expect(unnamed).toBe(written);
    process.env.FLOE_OAUTH_BROKER = "http://localhost:3000";
    try {
      const [other, asWritten] = await opens("https://slack.oauth.raycast.com/authorize");
      expect(other).toBe(asWritten);
    } finally {
      delete process.env.FLOE_OAUTH_BROKER;
    }
  });

  test("getTokens answers undefined without stored tokens and a TokenSet with them", async () => {
    const client = new api.OAuth.PKCEClient(clientOptions);
    const missing = client.getTokens();
    handleReply({ id: sent("request")[0].id, result: null });
    await expect(missing).resolves.toBeUndefined();
    const stored = client.getTokens();
    handleReply({ id: sent("request")[1].id, result: { accessToken: "a", expiresIn: 3600, updatedAt: new Date().toISOString() } });
    const tokens = await stored;
    expect(tokens).toBeInstanceOf(api.OAuth.TokenSet);
    expect(tokens?.accessToken).toBe("a");
    expect(sent("request").map((message) => message.method)).toEqual(["oauth.getTokens", "oauth.getTokens"]);
  });

  test("setTokens and removeTokens forward to the app", async () => {
    const client = new api.OAuth.PKCEClient(clientOptions);
    const saved = client.setTokens({ accessToken: "a" });
    const removed = client.removeTokens();
    expect(sent("request").map((message) => message.method)).toEqual(["oauth.setTokens", "oauth.removeTokens"]);
    expect(sent("request")[0].params).toMatchObject({ providerId: "github" });
    for (const message of sent("request")) handleReply({ id: message.id, result: null });
    await saved;
    await removed;
  });
});

describe("deprecated aliases", () => {
  test("point at the current components", () => {
    expect(api.ActionPanelItem).toBe(api.Action);
    expect(api.ActionPanelSection).toBe(api.ActionPanel.Section);
    expect(api.ActionPanelSubmenu).toBe(api.ActionPanel.Submenu);
    expect(api.CopyToClipboardAction).toBe(api.Action.CopyToClipboard);
    expect(api.OpenInBrowserAction).toBe(api.Action.OpenInBrowser);
    expect(api.OpenAction).toBe(api.Action.Open);
    expect(api.OpenWithAction).toBe(api.Action.OpenWith);
    expect(api.PasteAction).toBe(api.Action.Paste);
    expect(api.PushAction).toBe(api.Action.Push);
    expect(api.ShowInFinderAction).toBe(api.Action.ShowInFinder);
    expect(api.SubmitFormAction).toBe(api.Action.SubmitForm);
    expect(api.TrashAction).toBe(api.Action.Trash);
    expect(api.ListItem).toBe(api.List.Item);
    expect(api.ListSection).toBe(api.List.Section);
    expect(api.FormTextField).toBe(api.Form.TextField);
    expect(api.FormTextArea).toBe(api.Form.TextArea);
    expect(api.FormCheckbox).toBe(api.Form.Checkbox);
    expect(api.FormDatePicker).toBe(api.Form.DatePicker);
    expect(api.FormDropdown).toBe(api.Form.Dropdown);
    expect(api.FormDropdownItem).toBe(api.Form.Dropdown.Item);
    expect(api.FormDropdownSection).toBe(api.Form.Dropdown.Section);
    expect(api.FormSeparator).toBe(api.Form.Separator);
    expect(api.FormTagPicker).toBe(api.Form.TagPicker);
    expect(api.FormTagPickerItem).toBe(api.Form.TagPicker.Item);
    expect(api.ImageMask).toBe(api.Image.Mask);
    expect(api.AlertActionStyle).toBe(api.Alert.ActionStyle);
    expect(api.ToastStyle).toBe(api.Toast.Style);
  });

  test("the old clipboard functions send the same messages", async () => {
    await api.copyTextToClipboard("old copy");
    await api.pasteText("old paste");
    await api.clearClipboard();
    expect(sent()).toEqual([
      { type: "copy", text: "old copy" },
      { type: "paste", text: "old paste" },
      { type: "copy", text: "" },
    ]);
  });

  test("the old storage functions read and write LocalStorage", async () => {
    await api.clearLocalStorage();
    await api.setLocalStorageItem("legacy", "value");
    expect(await api.getLocalStorageItem("legacy")).toBe("value");
    expect(await api.LocalStorage.getItem("legacy")).toBe("value");
    expect(await api.allLocalStorageItems()).toEqual({ legacy: "value" });
    await api.removeLocalStorageItem("legacy");
    expect(await api.allLocalStorageItems()).toEqual({});
  });
});
