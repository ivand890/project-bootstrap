// Night factory launcher for T3 Code workflows. setup.sh copies this file and gate.sh to
// <T3 home>/workflows/night-factory/; each project has a small stub next to that folder.
//
// Each job runs gate.sh on its schedule and opens a thread only when there is work. It
// starts the thread and nothing else: the night-factory skill runs the night.
// T3, Effect, Schema, Option and Schedule are globals T3 sets before it loads a workflow.
import { execFile } from "node:child_process";
import { stat } from "node:fs/promises";
import { homedir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

declare const T3: any, Effect: any, Schema: any, Option: any, Schedule: any;

type JobName = "run" | "triage" | "answers";
type Job = { at: string; title: string; prompt: string };
export type Factory = {
  id: string;
  project: string;
  /** "shadow" records each decision and opens no thread. */
  mode: "shadow" | "live";
  authors: string;
  jobs: Partial<Record<JobName, Job>>;
};

const GATE = fileURLToPath(new URL("./gate.sh", import.meta.url));

// Asynchronous on purpose: this runs inside the T3 server, which a sync call would block.
const runGate = (args: string[]) =>
  Effect.tryPromise({
    try: () =>
      new Promise<string>((resolve, reject) => {
        execFile("bash", [GATE, ...args], { timeout: 120_000, maxBuffer: 8 << 20 }, (error, stdout, stderr) => {
          if (error) return reject(new Error(stderr.trim().split("\n").pop() || error.message));
          try {
            const { decision } = JSON.parse(stdout);
            if (decision !== "open" && decision !== "skip") throw new Error();
            resolve(stdout.trim());
          } catch {
            reject(new Error("gate.sh printed no decision"));
          }
        });
      }),
    catch: (error: unknown) => error,
  });

// A retry may report an existing claim and end successfully without processing anything.
const completed = (runId: string) =>
  Effect.tryPromise({
    try: async () => {
      if (!/^[A-Za-z0-9_-]{8,100}$/.test(runId)) return false;
      const state = process.env.XDG_STATE_HOME || join(homedir(), ".local", "state");
      const marker = join(state, "night-factory", "claims", runId, "complete");
      return stat(marker).then((s) => s.isDirectory(), () => false);
    },
    catch: (error: unknown) => error,
  });

const define = (factory: Factory, name: JobName, job: Job) => {
  const key = `night-factory/${factory.id}/${name}`;
  // Ignore legacy shared memory since it may contain unprocessed shadow decisions.
  const seenKey = `${factory.mode}/seen`;
  const stored = (entry: string) =>
    Effect.map(T3.store.entry(`${key}/${entry}`, Schema.Unknown).get, (value: any) =>
      JSON.stringify(Option.getOrElse(value, () => null)),
    );

  return T3.workflow(
    `night-factory-${factory.id}-${name}`,
    {
      version: 1,
      payload: Schema.Struct({ scheduledAt: Schema.String }),
      triggers: [T3.daily(job.at)],
    },
    (_: { scheduledAt: string }, { id: runId }: { id: string }) =>
      Effect.gen(function* () {
        const paused = yield* T3.step("paused", { returns: Schema.String }, stored("paused"));
        if (paused !== "null" && paused !== "false") return yield* T3.skip("paused");

        const seen = yield* T3.step("seen", { returns: Schema.String }, stored(seenKey));
        const args = [factory.project, name];
        if (name !== "run") args.push("--authors", factory.authors, "--seen", seen);
        const checked = yield* T3.step.try(
          "gate",
          { returns: Schema.String, retry: { times: 2, schedule: Schedule.spaced("30 seconds") } },
          runGate(args),
        );
        // A gate that cannot tell opens the thread, as the scheduled task always did: the
        // job then reports what is broken where the user already looks.
        const gate =
          checked.outcome === "done"
            ? JSON.parse(checked.value)
            : { decision: "open", reason: `gate failed: ${checked.reason}`, issues: [], seen: null };
        const remember = () =>
          T3.step(
            "remember",
            { returns: Schema.Boolean },
            gate.seen === null
              ? Effect.succeed(false)
              : Effect.map(T3.store.entry(`${key}/${seenKey}`, Schema.Unknown).set(gate.seen), () => true),
          );
        const numbers = gate.issues.map((n: number) => `#${n}`).join(", ");
        yield* T3.title(`${job.title}: ${gate.reason}${numbers && ` (${numbers})`}`);

        if (gate.decision === "skip") {
          yield* remember();
          return yield* T3.skip(gate.reason);
        }
        const result = { decision: "open", mode: factory.mode, reason: gate.reason, issues: gate.issues };
        if (factory.mode !== "live") {
          yield* remember();
          return result;
        }

        const note = checked.outcome === "done"
          ? `A script found work before this thread opened: ${gate.reason}${numbers && `; issues ${numbers}`}. That is a hint to check, not a closed list.`
          : "The script that looks for work before this thread opens failed. Check the config, gh and the network first, and report what is broken.";
        // If the first turn fails, T3 starts the step once more in a new thread. The run key
        // lets that second thread see that the job was already taken.
        const confirmation = gate.seen === null ? "" :
          '\nOnly if this thread obtained STATUS:claimed and processed the entire proposed batch, before reporting run bash "$SKILL_DIR/scripts/claim.sh" ' +
          runId + ' --complete. On STATUS:already_claimed, report and stop without confirming.';
        const thread = yield* T3.agent.try("thread", {
          project: factory.project,
          title: job.title,
          brief: `${job.prompt}\n\nRun key: ${runId}\n${note}${confirmation}`,
        });
        // Kept only now: work offered to a thread that failed must be offered again.
        if (thread.outcome !== "done") return yield* T3.stop(`the thread failed: ${thread.reason}`);
        if (gate.seen !== null) {
          const confirmed = yield* T3.step("confirmed", { returns: Schema.Boolean }, completed(runId));
          if (!confirmed) return yield* T3.stop("Pass incomplete. Keeping previous memory for the next run.");
          yield* remember();
        }
        return result;
      }),
  );
};

export const factory = (options: Factory) =>
  (Object.entries(options.jobs) as [JobName, Job][]).map(([name, job]) => define(options, name, job));
