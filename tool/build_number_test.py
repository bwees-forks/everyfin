#!/usr/bin/env python3
"""Checks the number that tool/env.sh gives every build, by which phones, TVs and shops tell which of two is newer."""
import os, pathlib, shutil, subprocess, tempfile, unittest

HERE = pathlib.Path(__file__).resolve().parent
# What copies had that are out there from before: 0.1.2 was 102.
HIGHEST_BEFORE = 102
# Google takes none above.
HIGHEST = 2_100_000_000


class BuildNumber(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = pathlib.Path(folder.name)
        self.code = self.folder / "code"
        (self.code / "tool").mkdir(parents=True)
        shutil.copy(HERE / "env.sh", self.code / "tool")
        self.git("init", "--quiet")
        self.commit("2026-12-26T20:00:00Z")

    def git(self, *command, **environment):
        settings = {"GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_SYSTEM": os.devnull, **environment}
        who = ["-c", "user.name=Someone", "-c", "user.email=someone@example.org"]
        # Git tidies up behind a commit, and would still do so while a test takes its folder away.
        still = ["-c", "maintenance.auto=false"]
        subprocess.run(["git", "-C", self.code, *who, *still, *command], check=True, env={**os.environ, **settings})

    def commit(self, moment):
        self.git("add", ".")
        self.git("commit", "--quiet", "--allow-empty", "--message", "a change", GIT_COMMITTER_DATE=moment, GIT_AUTHOR_DATE="2030-01-01T00:00:00Z")

    def read(self, code=None, **environment):
        settings = {name: value for name, value in os.environ.items() if name != "BUILD_NUMBER"}
        command = ["bash", "-euc", 'source "$1/tool/env.sh"; build_number', "-", code or self.code]
        return subprocess.run(command, check=True, capture_output=True, text=True, env={**settings, **environment}).stdout.strip()

    def test_is_higher_than_that_of_every_copy_out_there(self):
        self.assertGreater(int(self.read()), HIGHEST_BEFORE)
        self.assertGreater(int(self.read(HERE.parent)), HIGHEST_BEFORE)
        self.assertLess(int(self.read(HERE.parent)), HIGHEST)

    def test_rises_with_every_change(self):
        # A rebase gives many changes the same second, and the clock of a computer can be behind that of another.
        for moment in ["2026-12-26T20:00:00Z", "2026-12-26T20:00:00Z", "2026-12-26T20:00:20Z", "2026-12-26T20:01:00Z", "2026-12-26T19:00:00Z"]:
            with self.subTest(moment):
                before = int(self.read())

                self.commit(moment)

                self.assertGreater(int(self.read()), before)

    def test_rises_when_the_newest_change_is_made_anew(self):
        before = int(self.read())

        self.git("commit", "--quiet", "--amend", "--allow-empty", "--no-edit", GIT_COMMITTER_DATE="2026-12-26T20:00:01Z")

        self.assertGreater(int(self.read()), before)

    def test_is_above_both_sides_that_were_brought_together(self):
        self.git("switch", "--quiet", "--create", "other")
        for _ in range(3):
            self.commit("2026-12-26T20:00:00Z")
        other = int(self.read())
        self.git("switch", "--quiet", "-")
        self.commit("2026-12-26T20:00:01Z")

        self.git("merge", "--quiet", "--no-edit", "other", GIT_COMMITTER_DATE="2026-12-26T20:00:01Z")

        self.assertGreater(int(self.read()), other)

    def test_is_the_same_wherever_the_same_change_is_built(self):
        self.commit("2026-12-26T20:00:00Z")
        copy = self.folder / "copy"

        subprocess.run(["git", "clone", "--quiet", self.code.as_uri(), copy], check=True)

        self.assertEqual(self.read(copy), self.read())

    def test_is_none_without_the_whole_history_which_would_make_it_lower(self):
        self.commit("2026-12-26T20:00:00Z")
        newest = self.folder / "newest"

        subprocess.run(["git", "clone", "--quiet", "--depth", "1", self.code.as_uri(), newest], check=True)

        with self.assertRaises(subprocess.CalledProcessError) as failure:
            self.read(newest)
        self.assertIn("git fetch --unshallow", failure.exception.stderr)

    def test_can_be_handed_on_to_a_place_without_the_history(self):
        shutil.rmtree(self.code / ".git")

        self.assertEqual(self.read(BUILD_NUMBER="4711"), "4711")
        with self.assertRaises(subprocess.CalledProcessError):
            self.read(GIT_CEILING_DIRECTORIES=str(self.folder))


if __name__ == "__main__":
    unittest.main()
