#!/usr/bin/env python3
"""Checks what sign_apple.sh takes for Apple's shop, in which order it signs, and that nothing of the keys stays behind. Apple's tools
are pretended, and the certificate is made for each run. On a Mac .github/workflows/check-apple.yml does the same with the real ones."""
import datetime, json, os, pathlib, plistlib, re, shutil, subprocess, sys, tempfile, unittest

sys.dont_write_bytecode = True  # Keeps the source folder clean.
HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE / "toolchain"))
import try_apple_keys as keys

SIGN = HERE / "toolchain/sign_apple.sh"
# Both of Apple's tools are this one. It writes down what it was asked, and where the keychains of whoever asked are.
PRETENDED = '''#!/usr/bin/env python3
import json, os, pathlib, sys

here = pathlib.Path(__file__).parent
name, words = pathlib.Path(sys.argv[0]).name, sys.argv[1:]
with (here / "asked.jsonl").open("a") as file:
    file.write(json.dumps([os.environ["HOME"], name, *words]) + "\\n")
if words[0] == "create-keychain":
    pathlib.Path(words[-1]).write_text("keys")
elif words[0] == "delete-keychain":
    pathlib.Path(words[-1]).unlink()
elif words[0] == "-dvv":
    print("Authority=Apple Distribution: Nobody", file=sys.stderr)
sys.exit((here / "fails").exists() and (here / "fails").read_text() in words)
'''


class Signing(unittest.TestCase):
    def setUp(self):
        self.folder = pathlib.Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.tools, self.rest, self.keys, self.app = (self.folder / name for name in ("tools", "rest", "keys", "Everyfin.app"))
        for folder in (self.tools, self.rest, self.keys):
            folder.mkdir()
        for tool in ("security", "codesign"):
            (self.tools / tool).write_text(PRETENDED)
            (self.tools / tool).chmod(0o755)
        for part in ("App", "Flutter"):
            (self.app / f"Frameworks/{part}.framework").mkdir(parents=True)
        (self.app / "Info.plist").write_bytes(plistlib.dumps({"CFBundleIdentifier": keys.NAME}))
        keys.write_certificate(self.keys)
        keys.write_profile(self.keys, "ios")
        keys.write_profile(self.keys, "tvos")

    def sign(self, system="ios", **names):
        environment = {"PATH": f"{self.tools}:{os.environ['PATH']}", "HOME": str(self.folder), "TMPDIR": str(self.rest), "APPLE_KEYS": str(self.keys)}
        done = subprocess.run([shutil.which("bash"), SIGN, self.app, system], env=environment | names, capture_output=True, text=True, timeout=60)
        return done.returncode, done.stdout + done.stderr

    def read_asked(self, tool):
        log = self.tools / "asked.jsonl"
        lines = [json.loads(line) for line in log.read_text().splitlines()] if log.exists() else []
        return [(home, words) for home, name, *words in lines if name == tool]

    def test_signs_from_the_inside_out(self):
        for system in ("ios", "tvos"):
            with self.subTest(system):
                code, said = self.sign(system)

                self.assertEqual(code, 0, said)
                signed = [words for _, words in self.read_asked("codesign") if "--sign" in words][-3:]
                self.assertEqual([pathlib.Path(words[-1]).name for words in signed], ["App.framework", "Flutter.framework", "Everyfin.app"])
                self.assertEqual(["--entitlements" in words for words in signed], [False, False, True])
                self.assertTrue(all("--timestamp" in words for words in signed))
                self.assertEqual((self.app / "embedded.mobileprovision").read_bytes(), (self.keys / f"{system}.mobileprovision").read_bytes())
                self.assertTrue(any("-R=anchor apple generic" in words for _, words in self.read_asked("codesign")))

    def test_asks_apple_nothing_for_a_try(self):
        code, said = self.sign(TRY_SIGNING="yes")

        self.assertEqual(code, 0, said)
        asked = [words for _, words in self.read_asked("codesign")]
        self.assertFalse(any("--timestamp" in words or "-R=anchor apple generic" in words for words in asked))
        self.assertEqual(sum("--timestamp=none" in words for words in asked), 3)

    def test_nothing_of_the_keys_stays_behind(self):
        for fails in ("none", "import", "--entitlements"):
            with self.subTest(fails):
                (self.tools / "fails").write_text(fails)

                code, said = self.sign()

                self.assertEqual(code == 0, fails == "none")
                self.assertEqual(self.read_asked("security")[-1][1][0], "delete-keychain")
                self.assertEqual(list(self.rest.iterdir()), [])
                self.assertNotIn(keys.PASSWORD, said)

    def test_leaves_the_keychains_of_whoever_signs_alone(self):
        self.sign()

        homes = {home for tool in ("security", "codesign") for home, _ in self.read_asked(tool)}
        self.assertEqual(len(homes), 1)
        self.assertNotIn(str(self.folder), homes)

    def test_takes_no_profile_that_the_shop_would_not(self):
        yesterday = datetime.datetime.now() - datetime.timedelta(days=1)
        for changes, reason in (
            ({"Platform": ["tvOS"]}, "is for tvOS and not for iOS"),
            ({"ExpirationDate": yesterday}, f"ended on {yesterday:%Y-%m-%d}"),
            ({"DeveloperCertificates": [b"another one"]}, "does not know the certificate"),
            ({"ProvisionedDevices": ["ID-1"]}, "is not for the App Store"),
            ({"ProvisionsAllDevices": True}, "is not for the App Store"),
            ({"rights": {"get-task-allow": True}}, "is not for the App Store"),
            ({"rights": {"application-identifier": f"{keys.TEAM}.*"}}, f"is for {keys.TEAM}.* and not for {keys.TEAM}.{keys.NAME}"),
        ):
            with self.subTest(reason):
                keys.write_profile(self.keys, "ios", **changes)

                code, said = self.sign()

                self.assertEqual((code, self.read_asked("codesign"), self.read_asked("security")), (1, [], []))
                self.assertIn(reason, said)

    def test_says_what_is_missing_or_wrong(self):
        for name, content, reason in (
            ("ios.mobileprovision", b"nonsense", "is no profile of Apple"),
            ("ios.mobileprovision", None, "has no ios.mobileprovision"),
            ("password", b"another one", "The password does not open"),
            ("distribution.p12", None, "has no distribution.p12"),
        ):
            with self.subTest(reason):
                before = (self.keys / name).read_bytes()
                (self.keys / name).unlink() if content is None else (self.keys / name).write_bytes(content)

                code, said = self.sign()

                self.assertEqual((code, self.read_asked("codesign")), (1, []))
                self.assertIn(reason, said)
                (self.keys / name).write_bytes(before)

    def test_takes_no_certificate_of_another_kind(self):
        keys.write_certificate(self.keys, kind="Apple Development")
        keys.write_profile(self.keys, "ios")

        code, said = self.sign()

        self.assertEqual((code, self.read_asked("codesign")), (1, []))
        self.assertIn('of another kind than "Apple Distribution"', said)


class Page(unittest.TestCase):
    def test_names_every_key_that_github_needs(self):
        asked = set(re.findall(r"secrets\.(\w+)", (HERE.parent / ".github/workflows/testflight.yml").read_text()))
        lines = (HERE.parent / "docs/apple.md").read_text().splitlines()
        self.assertEqual({name for line in lines if line.endswith("| yes |") for name in re.findall(r"`(APPLE_\w+)`", line)}, asked)


class Workflow(unittest.TestCase):
    def test_only_the_owner_sends(self):
        """GitHub lets everybody who may write in the repository start a job by hand, and any part of a finished one again."""
        jobs = re.split(r"^  (?=\w+:$)", (HERE.parent / ".github/workflows/testflight.yml").read_text().partition("\njobs:\n")[2], flags=re.M)[1:]
        self.assertEqual([job.partition(":")[0] for job in jobs], ["keys", "send"])
        for job in jobs:
            self.assertIn("\n    if: github.triggering_actor == github.repository_owner\n", job)


if __name__ == "__main__":
    unittest.main()
