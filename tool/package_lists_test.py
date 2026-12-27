#!/usr/bin/env python3
"""Checks what a release would find in a package: that the lists of what belongs in one know every file that comes with the app,
and that nothing in the app looks like an address in the network of whoever built it. A release is late to find out."""
import pathlib, re, unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
CLIENT = ROOT / "apps/client"
# Has to be what tool/release.sh looks for.
HOME = r"192\.168\.[0-9]+\.[0-9]+"


class PackageLists(unittest.TestCase):
    def test_have_every_file_of_the_app(self):
        files = [file.relative_to(CLIENT).as_posix() for file in (CLIENT / "assets").rglob("*") if file.is_file()]
        lists = sorted((ROOT / "tool/toolchain").glob("package*.txt"))
        self.assertTrue(files and lists)

        for package in lists:
            lines = package.read_text().splitlines()
            missing = [file for file in files if not any(line.endswith(f"flutter_assets/{file}") for line in lines)]
            with self.subTest(package.name):
                self.assertEqual(missing, [])

    def test_name_no_address_in_a_network_at_home(self):
        self.assertIn(HOME, (ROOT / "tool/release.sh").read_text())
        parts = [CLIENT / "assets", CLIENT / "lib", *(ROOT / "packages").glob("*/lib")]
        texts = [file for part in parts for file in part.rglob("*") if file.suffix in {".dart", ".json", ".txt"}]
        self.assertTrue(texts)

        self.assertEqual([file.relative_to(ROOT).as_posix() for file in texts if re.search(HOME, file.read_text())], [])


if __name__ == "__main__":
    unittest.main()
