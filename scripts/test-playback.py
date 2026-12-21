"""Negative controls for the Dart playback verifier. No player or network needed."""
import array
import math
from pathlib import Path
import subprocess
import tempfile
import unittest
import wave


class PlaybackTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.frames = self.root / 'frames.txt'
        self.renderer = self.root / 'stdout.txt'
        self.renderer.write_text('VideoOutput: Using D3D11 rendering.\nVideoOutput: Using S/W rendering.')
        self.valid = ''.join(
            f'{mode} 1 320 180 fe0000ff\n{mode} 4 240 135 0000ffff\n'
            for mode in ['d3d11', 'software']) + 'complete\n'
        self.frames.write_text(self.valid)
        self.tone('software', 440)
        self.tone('d3d11', 440)

    def tone(self, mode, hz):
        with wave.open(str(self.root / f'{mode}.wav'), 'wb') as output:
            output.setparams((1, 2, 48000, 0, 'NONE', ''))
            output.writeframes(array.array('h', (
                round(4000 * math.sin(i * math.tau * hz / 48000))
                for i in range(14000))).tobytes())

    def check(self, expected):
        result = subprocess.run(
            ['dart', str(Path(__file__).with_name('check-playback.dart')), str(self.root)],
            capture_output=True, text=True, timeout=30)
        if expected is None:
            self.assertEqual(result.returncode, 0, result.stderr)
        else:
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(expected, result.stderr)

    def test_evidence(self):
        self.check(None)
        for bad in ('000000ff', 'fe0000ff'):
            self.frames.write_text(self.valid.replace('0000ffff', bad))
            self.check('Unexpected frame')
        self.frames.write_text(self.valid)
        for hz in (0, 880):
            self.tone('software', hz)
            self.check('440 Hz tone')
        self.renderer.write_text('VideoOutput: Using S/W rendering.')
        self.check('Missing D3D11 output')


if __name__ == '__main__':
    unittest.main()
