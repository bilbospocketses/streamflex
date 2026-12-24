"""Tests for .github/scripts/stall-watch.ps1's exit code: a step may read green only when its command ended with 0.

Run: python -m unittest discover -s tests/qa -p "test_*.py" -v

They need Linux and pwsh (GitHub's Ubuntu runners have it), and fail without it. The script's own CI steps run on
Windows, where Ctrl+C ends PowerShell's script the way SIGINT does here; that is not tested. No wait has a time limit:
each ends on its event, and CI runs this under stall-watch.sh.
"""

import os
import select
import signal
import subprocess
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[2] / ".github" / "scripts" / "stall-watch.ps1"
WATCH = ["pwsh", "-NoProfile", "-File", str(SCRIPT), "Test"]


class ExitCode(unittest.TestCase):
    def start(self, shell):
        """The watcher running `sh -c SHELL`, which must first print "ready <its pid>"; returns the watcher and a
        descriptor of the command's process, which polls readable once that process has ended."""
        # stall-watch.sh, which runs this in CI, starts its command in the background, where bash has it ignore
        # SIGINT; the watcher would inherit that and never see the test's. One this process handles is not inherited
        self.addCleanup(signal.signal, signal.SIGINT, signal.signal(signal.SIGINT, signal.default_int_handler))
        watcher = subprocess.Popen([*WATCH, "sh", "-c", shell], stdout=subprocess.PIPE, text=True,
                                   start_new_session=True)

        def stop_survivors():
            try:
                os.killpg(watcher.pid, signal.SIGKILL)  # the watcher's own group: it and its command
            except ProcessLookupError:
                pass
            watcher.wait()
            watcher.stdout.close()

        self.addCleanup(stop_survivors)
        line = watcher.stdout.readline().split()
        self.assertEqual(line[:1], ["ready"], line)
        command = os.pidfd_open(int(line[1]))
        self.addCleanup(os.close, command)
        return watcher, command

    def test_an_uninterrupted_watcher_ends_with_its_own_code(self):
        for command, setting, code in ((["sh", "-c", "exit 0"], {}, 0), (["sh", "-c", "exit 7"], {}, 7), ([], {}, 2),
                                       (["no-such-program-for-stall-watch"], {}, 127),
                                       (["sh", "-c", "exit 0"], {"STALL_S": "not-a-number"}, 1)):
            with self.subTest(command=command, setting=setting):
                run = subprocess.run([*WATCH, *command], env={**os.environ, **setting},
                                     stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
                self.assertEqual(run.returncode, code, run.stderr)

    def test_no_exit_code_hangs_on_the_exit_statement(self):
        # An interrupt between an exit's code and the exit itself hits a moment no test can hold the script in, so
        # this reads the script: each exit gives its code to the host first, and the last finally always sets one
        lines = [line.strip() for line in SCRIPT.read_text(encoding="utf-8").splitlines()]
        code = [line for line in lines if line and not line.startswith("#")]
        exits = [i for i, line in enumerate(code) if line.startswith("exit")]
        self.assertEqual([code[i - 2:i + 1] for i in exits],
                         [[f"$own = {own}", "$Host.SetShouldExit($own)", "exit $own"]
                          for own in ("2", "127", "124", "$code")])
        self.assertEqual(code[:2], ["$own = $null", "try {"])
        self.assertEqual(sum(line.startswith("$own =") for line in code), 5)
        last = len(code) - 1 - code[::-1].index("} finally {")
        self.assertEqual(code[last + 1], "$Host.SetShouldExit($own ?? 130)")

    def test_an_interrupted_watcher_fails_the_step_and_stops_its_command(self):
        watcher, command = self.start('echo "ready $$"; exec sleep 3600')
        watcher.send_signal(signal.SIGINT)  # to the watcher alone, never to its command
        self.assertEqual(watcher.wait(), 130)
        self.assertTrue(select.select([command], [], [], 0)[0], "the command outlived its watcher")


if __name__ == "__main__":
    unittest.main()
