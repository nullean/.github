#!/usr/bin/env python3
"""Runs a command under a pseudo-terminal, the way a terminal does, and sends it a signal once it is ready.
Usage: pty-run.py <state dir> <group|pid> <command>...
The command is the launcher around fake-tool.sh in FAKE_STATE_DIR mode. Once the tool writes <state dir>/pid:
  group  SIGINT goes to the whole foreground process group, which is what a terminal's Ctrl-C does
  pid    SIGINT goes to the launcher alone
Half a second later SIGTERM goes to the launcher. The exit status of the launcher is this script's exit status.
"""
import os, pty, select, signal, sys, time

state, mode, cmd = sys.argv[1], sys.argv[2], sys.argv[3:]
pid, master = pty.fork()  # the child gets a controlling terminal and becomes a session leader, so its pid is its pgid
if pid == 0:
    os.environ["FAKE_STATE_DIR"] = state
    os.execvp(cmd[0], cmd)


def pump(seconds):
    end = time.time() + seconds
    while time.time() < end:
        if select.select([master], [], [], 0.05)[0]:
            try:
                os.read(master, 4096)
            except OSError:
                return


for _ in range(200):
    if os.path.exists(os.path.join(state, "pid")):
        break
    pump(0.05)
else:
    os.kill(pid, signal.SIGKILL)
    sys.exit("pty-run: the tool never started")

if mode == "group":
    os.killpg(pid, signal.SIGINT)
else:
    os.kill(pid, signal.SIGINT)
pump(0.5)
os.kill(pid, signal.SIGTERM)
_, status = os.waitpid(pid, 0)
sys.exit(os.WEXITSTATUS(status) if os.WIFEXITED(status) else 100 + os.WTERMSIG(status))
