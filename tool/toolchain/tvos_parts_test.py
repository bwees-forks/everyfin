#!/usr/bin/env python3
"""Tries tvos_parts.sh without a Mac or a network. Everything it calls only pretends here."""
import os, pathlib, re, subprocess, tempfile, unittest

HERE = pathlib.Path(__file__).resolve().parent
ENV = (HERE.parent / "env.sh").read_text()
ENGINE = [line.split()[1] for line in (HERE / "tvos.txt").read_text().splitlines() if not line.startswith("#")]

PROGRAMS = {
    "git": f"echo {re.search('^flutter_tvos_commit=(.+)$', ENV, re.M)[1]}",
    "curl": 'printf good >"$4"; [[ $4 != *"/${CUT_OFF:-none}" ]] || { printf half >"$4"; exit 1; }; echo "$4" >>"$CALLS"',
    "shasum": 'read -r _ file; [ "$(<"$file")" = good ]',
}
TOOL = """cd "$(dirname "$0")/.."
[ -d engine_artifacts ] || { mkdir engine_artifacts; ls ../artifacts | grep zip >engine_artifacts/from; }
exit ${TOOL_FAILS:-0}"""


class TvosParts(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = pathlib.Path(folder.name)
        self.tool = self.root / "sdks/flutter-tvos"
        self.engine = self.tool / "engine_artifacts"
        self.downloads = self.root / "sdks/artifacts"
        self.calls = self.root / "calls"
        self.calls.touch()
        for name, text in PROGRAMS.items():
            self.write(self.root / "bin" / name, text)
        self.write(self.tool / "bin/flutter-tvos", TOOL)
        self.write(self.tool / "bin/internal/engine.version", "engine-1")
        (self.tool / "bin/internal/flutter.version").write_text(re.search("^flutter_commit=(.+)$", ENV, re.M)[1])

    def write(self, file, text):
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(f"#!/usr/bin/env bash\n{text}\n")
        file.chmod(0o755)

    def run_it(self, **env):
        roots = {"FLUTTER_TVOS_ROOT": self.tool, "OFFICIAL_FLUTTER_ROOT": self.root / "sdks/flutter", "CALLS": self.calls}
        path = f"{self.root / 'bin'}:{os.environ['PATH']}"
        run = subprocess.run([HERE / "tvos_parts.sh"], env={**os.environ, **roots, "PATH": path, **env}, capture_output=True, text=True)
        return run.returncode == 0

    def files(self):
        return {file.name: file.read_text() for file in self.downloads.iterdir()} if self.downloads.exists() else None

    def test_gives_the_tool_the_engine_and_leaves_nothing_beside_it(self):
        self.assertTrue(self.run_it())

        self.assertEqual((self.engine / "from").read_text().split(), sorted(ENGINE))
        self.assertIsNone(self.files())

    def test_leaves_what_somebody_else_has_there(self):
        self.downloads.mkdir()
        theirs = {"notes.txt": "mine", ENGINE[0]: "good"}
        for name, text in theirs.items():
            (self.downloads / name).write_text(text)

        for run in ("the first", "with the engine there already"):
            with self.subTest(run):
                self.assertTrue(self.run_it())
                self.assertEqual(self.files(), theirs)
        self.assertEqual(len(self.calls.read_text().split()), len(ENGINE) - 1)

    def test_fetches_nothing_where_all_of_it_lies_there(self):
        self.downloads.mkdir()
        for name in ENGINE:
            (self.downloads / name).write_text("good")

        self.assertTrue(self.run_it())

        self.assertEqual(self.calls.read_text(), "")
        self.assertEqual(self.files(), dict.fromkeys(ENGINE, "good"))

    def test_does_not_take_another_engine_that_lies_there(self):
        self.downloads.mkdir()
        (self.downloads / ENGINE[1]).write_text("other")

        self.assertFalse(self.run_it())

        self.assertEqual(self.files(), {ENGINE[1]: "other"})
        self.assertFalse(self.engine.exists())

    def test_begins_anew_after_it_was_cut_off(self):
        for how in ({"CUT_OFF": ENGINE[-1]}, {"TOOL_FAILS": "1"}):
            with self.subTest(how):
                self.assertFalse(self.run_it(**how))
                self.assertIsNone(self.files())
                self.assertFalse(self.engine.exists())
        self.assertTrue(self.run_it())
        self.assertEqual((self.engine / "from").read_text().split(), sorted(ENGINE))


if __name__ == "__main__":
    unittest.main()
