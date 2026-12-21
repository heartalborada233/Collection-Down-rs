"""Dry-run the same admission checks as Release without publishing anything."""
import hashlib
import json
import runpy
import tempfile
import unittest
from pathlib import Path

stage = runpy.run_path(str(Path(__file__).with_name('stage-release.py')))


class ReleaseTest(unittest.TestCase):
    def assemble(self, version="1.2.3"):
        root = tempfile.TemporaryDirectory()
        self.addCleanup(root.cleanup)
        self.src = Path(root.name) / 'artifacts'
        self.dest = Path(root.name) / 'dist'
        self.gui = self.tui = version
        for artifact, name in stage['expected'](self.gui, self.tui):
            path = self.src / artifact / name
            path.parent.mkdir(exist_ok=True, parents=True)
            path.write_text(name)
            if artifact.startswith('windows-') or artifact == 'android':
                sha = hashlib.sha256(path.read_bytes()).hexdigest()
                path.with_name(name + '.sha256').write_text(f'{sha}  {name}\n')
                if artifact.startswith('windows-'):
                    path.with_name(name + '.verified.json').write_text(json.dumps(
                        dict(sha256=sha, arch=artifact[8:], d3d11=True, software=True)))
        self.arm = next((self.src / 'windows-arm64').glob('*.zip'))

    def collect(self):
        stage['collect'](self.src, self.dest, self.gui, self.tui)

    def test_version_contract(self):
        gui = stage["gui_version"]
        check = stage["validate_tag"]
        self.assertEqual(gui("name: app\nversion: 1.2.3+42\n"), "1.2.3")
        self.assertFalse(check("v1.2.3", "1.2.3", "1.2.3"))
        for invalid in ["1.02.3", "1.0", "1.0.0-01", "1.0.0-b..1", "1.2.3+four"]:
            with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                gui("version: " + invalid)
        for invalid in ["v1.2.4", "1.2.3", "v1.2.3-rc.1", "v1.2.3+42"]:
            with self.subTest(tag=invalid), self.assertRaises(ValueError):
                check(invalid, "1.2.3", "1.2.3")
        with self.assertRaises(ValueError):
            check("v1.2.3", "1.2.3", "1.2.2")

    def test_prerelease(self):
        self.assemble("1.2.3-rc.1")
        self.assertEqual(stage["gui_version"]("version: 1.2.3-rc.1+7"), self.gui)
        self.assertTrue(stage["validate_tag"]("v1.2.3-rc.1", self.gui, self.tui))
        self.collect()
        packages = (self.dest / "SHA256SUMS").read_text().splitlines()
        self.assertEqual(len(packages), 20)
        self.assertTrue(all("Collection-Down-1.2.3-rc.1-" in item for item in packages))

    def test_complete_release_excludes_reports(self):
        self.assemble()
        (self.src / 'windows-arm64' / 'unrelated.zip').write_bytes(b'logs')
        self.collect()
        checks = (self.dest / 'SHA256SUMS').read_text().splitlines()
        self.assertEqual(len(checks), 20)
        self.assertEqual(sum('-tui-' in line for line in checks), 9)
        self.assertEqual(len(list(self.dest.iterdir())), 25)
        for line in checks:
            digest, name = line.split('  ')
            self.assertEqual(hashlib.sha256((self.dest / name).read_bytes()).hexdigest(), digest)

    def test_missing_or_unverified(self):
        self.assemble()
        report = self.arm.with_suffix('.zip.verified.json')
        valid = json.loads(report.read_text())
        for invalid in [dict(d3d11=False), dict(software=False), dict(sha256='wrong'),
                        dict(arch='x64'), dict(d3d11='false')]:
            report.write_text(json.dumps({**valid, **invalid}))
            with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                self.collect()
            self.assertFalse(self.dest.exists())
        report.unlink()
        with self.assertRaises(FileNotFoundError):
            self.collect()

    def test_changed_or_missing_zip(self):
        self.assemble()
        self.arm.write_bytes(b'wrong')
        with self.assertRaises(ValueError):
            self.collect()
        self.arm.unlink()
        with self.assertRaises(ValueError):
            self.collect()
        self.assertFalse(self.dest.exists())


if __name__ == '__main__':
    unittest.main()
