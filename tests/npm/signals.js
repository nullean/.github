#!/usr/bin/env node
// Runs the launcher around the fake tool (fake-tool.sh) and checks how it treats signals and ordinary runs: stdin, arguments
// and exit statuses pass through, a signal-killed child gives 128+signo, SIGTERM and SIGHUP reach the child and the
// launcher waits for it and exits with its status, and SIGINT is forwarded once, never twice.
// Usage: node signals.js <pty-run.py> <command that runs the tool>...
"use strict";

const { spawn, spawnSync } = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const assert = require("node:assert/strict");

const [ptyRun, ...command] = process.argv.slice(2);
assert.ok(command.length > 0, "usage: signals.js <pty-run.py> <command>...");

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const alive = (pid) => {
  try {
    process.kill(pid, 0);
    return true;
  } catch (e) {
    if (e.code === "ESRCH") return false;
    throw e;
  }
};

// Runs the launcher with pipes for all three streams, so none of them is a terminal.
function launch(args, env, input) {
  const child = spawn(command[0], [...command.slice(1), ...args], {
    env: { ...process.env, ...env },
    stdio: ["pipe", "pipe", "pipe"],
  });
  const run = { child, stdout: "", stderr: "" };
  child.stdout.on("data", (d) => (run.stdout += d));
  child.stderr.on("data", (d) => (run.stderr += d));
  run.done = new Promise((resolve) => child.on("close", (code, signal) => resolve({ ...run, code, signal })));
  if (input !== undefined) child.stdin.end(input);
  return run;
}

async function until(what, predicate, ms = 10000) {
  const end = Date.now() + ms;
  while (Date.now() < end) {
    const value = predicate();
    if (value) return value;
    await sleep(25);
  }
  assert.fail(`timed out waiting for ${what}`);
}

// Every long-lived tool a test starts, so a failed assertion cannot leave one running (it would also hold the pipes open).
const started = new Set();
const read = (file) => (fs.existsSync(file) ? fs.readFileSync(file, "utf8") : "");
const stateDir = () => fs.mkdtempSync(path.join(os.tmpdir(), "launcher-signals-"));

// Starts the long-lived fake tool and waits until it has set its traps, so a signal cannot beat it (and so the child
// really did start: an assertion on a marker that nothing wrote would pass for the wrong reason).
async function startLongLived() {
  const dir = stateDir();
  const run = launch([], { FAKE_STATE_DIR: dir });
  const pid = Number(await until("the fake tool to start", () => read(path.join(dir, "pid")).trim()));
  started.add(pid);
  assert.ok(pid > 0 && alive(pid), "the fake tool is running");
  assert.notEqual(pid, run.child.pid, "the tool is a child of the launcher, not the launcher");
  return { dir, run, pid, signals: () => read(path.join(dir, "signals")) };
}

async function finish(t) {
  const result = await Promise.race([t.run.done, sleep(15000).then(() => null)]);
  if (alive(t.pid)) process.kill(t.pid, "SIGKILL");
  assert.ok(result, "the launcher exited");
  return result;
}

const tests = [];
const test = (name, fn) => tests.push([name, fn]);

test("an ordinary run passes stdin, arguments, streams and the exit status through", async () => {
  const r = await launch(["a", "b c"], { FAKE_STDIN: "1", FAKE_EXIT: "4" }, "hello").done;
  assert.equal(r.stdout, "stdin: hello\nargs: a b c\n");
  assert.equal(r.stderr, "to stderr\n");
  assert.equal(r.code, 4);
  assert.equal((await launch(["--version"], {}).done).stdout, "fake-tool 1.2.3\n");
  assert.equal((await launch(["x"], {}).done).code, 0);
});

for (const [name, expected] of [["TERM", 143], ["KILL", 137]]) {
  test(`a child killed by SIG${name} gives ${expected}`, async () => {
    const r = await launch([], { FAKE_SELF_KILL: name }).done;
    assert.equal(r.code, expected);
    assert.equal(r.signal, null, "the launcher exits by itself, it does not die from the signal");
  });
}

for (const signal of ["TERM", "HUP"]) {
  test(`SIG${signal} to the launcher reaches the child, which decides the exit status`, async () => {
    const t = await startLongLived();
    process.kill(t.run.child.pid, `SIG${signal}`);
    const r = await finish(t);
    assert.equal(t.signals(), `${signal}\n`, "the child got this signal and no other");
    assert.equal(r.code, 7, "the launcher exits with the status the child chose");
    assert.equal(alive(t.pid), false, "the child did not survive the launcher");
  });
}

test("SIGINT without a terminal is forwarded once, and the launcher waits for the child", async () => {
  const t = await startLongLived();
  process.kill(t.run.child.pid, "SIGINT");
  await until("the child to see SIGINT", () => t.signals() === "INT\n");
  await sleep(300);
  assert.equal(t.signals(), "INT\n", "exactly one SIGINT");
  assert.equal(alive(t.run.child.pid), true, "the launcher is still alive: the child ignored SIGINT");
  process.kill(t.run.child.pid, "SIGTERM");
  const r = await finish(t);
  assert.equal(t.signals(), "INT\nTERM\n");
  assert.equal(r.code, 7);
});

// A terminal needs a pty, which only python's standard library offers on both macOS and Linux.
// SIGNALS_PYTHON names another interpreter, so a run can check what happens when there is none.
const pythonName = process.env.SIGNALS_PYTHON || "python3";
const python = spawnSync(pythonName, ["--version"]).error ? null : pythonName;
class Skip extends Error {}
for (const [mode, expected, why] of [
  ["group", "INT\nTERM\n", "Ctrl-C reaches the child through the process group, so the launcher must not add a second SIGINT"],
  ["pid", "TERM\n", "a SIGINT to the launcher alone, with a terminal, is not forwarded and the launcher stays alive"],
]) {
  test(`with a terminal, SIGINT to the ${mode} gives the child ${expected.split("\n").filter(Boolean).join(", ")}`, async () => {
    if (!python) {
      // Under CI a missing python3 is a failure: a green run must mean the terminal case ran.
      assert.ok(!process.env.CI, `${pythonName} is missing and CI is set: the TTY path would go untested`);
      throw new Skip(`${pythonName} missing, TTY path not tested`);
    }
    const dir = stateDir();
    const r = spawnSync(python, [ptyRun, dir, mode, ...command], { encoding: "utf8", timeout: 30000 });
    const pid = Number(read(path.join(dir, "pid")).trim());
    assert.ok(pid > 0, `the tool started: ${r.stderr}`);
    if (alive(pid)) process.kill(pid, "SIGKILL");
    assert.equal(read(path.join(dir, "signals")), expected, why);
    assert.equal(r.status, 7, `the launcher exited with the child's status. ${r.stderr}`);
  });
}

(async () => {
  let failed = 0;
  let skipped = 0;
  for (const [name, fn] of tests) {
    try {
      await fn();
      console.log(`ok   ${name}`);
    } catch (e) {
      if (e instanceof Skip) {
        skipped++;
        console.log(`SKIPPED ${name}: ${e.message}`);
      } else {
        failed++;
        console.log(`FAIL ${name}\n${e && e.stack ? e.stack : e}`);
      }
    } finally {
      for (const pid of started) if (alive(pid)) process.kill(pid, "SIGKILL");
      started.clear();
    }
  }
  const passed = tests.length - failed - skipped;
  console.log(`signals: ${tests.length} tests, ${passed} passed, ${failed} failed, ${skipped} skipped`);
  // A skip is not a pass. Under CI the terminal tests must run, so a skip fails the run there too.
  process.exit(failed || (skipped && process.env.CI) ? 1 : 0);
})();
