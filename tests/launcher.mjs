// Runs the night-factory launcher against a small stand-in for T3's workflow globals.
// Needs a Node that loads .ts files; tests/run.sh skips it otherwise.
import assert from "node:assert/strict";
import { chmodSync, copyFileSync, mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";

class Eff {
  constructor(run) { this.run = run; }
  *[Symbol.iterator]() { return yield this; }
}
class End extends Error { constructor(kind, reason) { super(reason); this.kind = kind; } }
const eff = (run) => new Eff(run);

const store = new Map();
let threads, agentOutcome, defined;
const step = (name, options, effect) => eff(async () => {
  for (let left = options.retry?.times ?? 0; ; left--) {
    try { return await effect.run(); } catch (error) { if (left <= 0) throw error; }
  }
});
step.try = (name, options, effect) => eff(() =>
  step(name, options, effect).run().then((value) => ({ outcome: "done", value }), (e) => ({ outcome: "failed", reason: e.message })));
Object.assign(globalThis, {
  Effect: {
    gen: (body) => eff(async () => {
      const it = body();
      for (let next = it.next(); ; ) {
        if (next.done) return next.value;
        let value;
        try { value = await next.value.run(); } catch (error) { next = it.throw(error); continue; }
        next = it.next(value);
      }
    }),
    map: (effect, f) => eff(async () => f(await effect.run())),
    succeed: (value) => eff(async () => value),
    tryPromise: ({ try: f }) => eff(f),
  },
  Schema: { Struct: () => ({}), String: {}, Boolean: {}, Unknown: {} },
  Option: { getOrElse: (value, other) => value ?? other() },
  Schedule: { spaced: () => ({}) },
  T3: {
    daily: (at) => at,
    workflow: (name, options, body) => { defined.push({ name, options, body }); },
    step,
    store: { entry: (key) => ({
      get: eff(async () => store.get(key)),
      set: (value) => eff(async () => { store.set(key, value); }),
    }) },
    title: () => eff(async () => {}),
    skip: (reason) => eff(async () => { throw new End("skipped", reason); }),
    stop: (reason) => eff(async () => { throw new End("stopped", reason); }),
    agent: { try: (name, options) => eff(async () => { threads.push(options); return agentOutcome; }) },
  },
});

const dir = mkdtempSync(join(tmpdir(), "launcher-"));
copyFileSync(new URL("../skills/night-factory/workflow/launcher.ts", import.meta.url), join(dir, "launcher.ts"));
const { factory } = await import(pathToFileURL(join(dir, "launcher.ts")).href);
const gate = (script) => { writeFileSync(join(dir, "gate.sh"), script); chmodSync(join(dir, "gate.sh"), 0o755); };
const prints = (value) => gate(`printf '%s\\n' "$*" >> "$(dirname "$0")/args"\nprintf '%s' '${JSON.stringify(value)}'\n`);

const job = { at: "23:30", title: "Night factory: demo", prompt: "PROMPT" };
async function launch(mode, name = "run") {
  threads = []; defined = [];
  factory({ id: "demo-1", project: "/p", mode, authors: "octo", jobs: { [name]: job } });
  assert.equal(defined[0].name, `night-factory-demo-1-${name}`);
  assert.deepEqual(defined[0].options.triggers, ["23:30"]);
  try { return { kind: "completed", value: await defined[0].body({}, { id: "run-key-1" }).run() }; }
  catch (error) { if (error instanceof End) return { kind: error.kind, reason: error.message }; throw error; }
}
const seenKey = "night-factory/demo-1/triage/seen";
const open = { decision: "open", reason: "1 new or changed", issues: [7], counts: {}, seen: { v: 1, mark: "new" } };
agentOutcome = { outcome: "done" };

prints({ decision: "skip", reason: "nothing new", issues: [], seen: { v: 1, mark: "skip" } });
assert.deepEqual(await launch("live", "triage"), { kind: "skipped", reason: "nothing new" });
assert.equal(threads.length, 0, "a skip opens no thread");
assert.equal(store.get(seenKey).mark, "skip", "a skip is remembered");

prints(open);
assert.equal((await launch("shadow", "triage")).value.decision, "open");
assert.equal(threads.length, 0, "shadow mode opens no thread");

store.set(seenKey, { v: 1, mark: "old" });
agentOutcome = { outcome: "failed", reason: "limit" };
assert.equal((await launch("live", "triage")).kind, "stopped");
assert.equal(store.get(seenKey).mark, "old", "work given to a failed thread is offered again");

agentOutcome = { outcome: "done" };
assert.equal((await launch("live", "triage")).kind, "completed");
assert.equal(store.get(seenKey).mark, "new");
assert.equal(threads.length, 1);
assert.match(threads[0].brief, /^PROMPT\n\nRun key: run-key-1\n.*issues #7/);

gate("echo 'gate: git fetch origin failed' >&2; exit 1\n");
assert.equal((await launch("live")).kind, "completed");
assert.match(threads[0].brief, /looks for work before this thread opens failed/, "a broken gate opens the thread");
gate("echo surprise\n");
await launch("live");
assert.equal(threads.length, 1, "a gate without a decision opens the thread");

store.set("night-factory/demo-1/run/paused", true);
assert.deepEqual(await launch("live"), { kind: "skipped", reason: "paused" });
store.set("night-factory/demo-1/run/paused", false);
assert.equal((await launch("live")).kind, "completed");
console.log("launcher ok");
