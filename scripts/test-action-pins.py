#!/usr/bin/env python3
"""Every third-party action must be pinned to a full commit SHA with a version comment."""
import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
FILES = sorted((ROOT / '.github' / 'workflows').glob('*.yml')) + [
    ROOT / 'docs' / 'writer-model-and-recovery.md']  # its yaml example is copy-pasteable
USES = re.compile(r'^\s*(?:-\s*)?uses:\s*(\S+)')
SHA = re.compile(r'^[0-9a-f]{40}$')
PINNED = re.compile(r'@[0-9a-f]{40}\s+#\s*v\d+[^ ]*\s*$')


class ActionPins(unittest.TestCase):
    def test_third_party_actions_are_pinned(self):
        seen = 0
        for path in FILES:
            text = path.read_text(encoding='utf-8')
            for number, line in enumerate(text.splitlines(), 1):
                match = USES.search(line)
                if not match:
                    continue
                seen += 1
                reference = match.group(1)
                if reference.startswith('./'):
                    continue
                self.assertRegex(line, PINNED,
                                 f'{path.name}:{number}: {line.strip()}')
                action, _, sha = reference.rpartition('@')
                self.assertTrue(SHA.match(sha), f'{path.name}:{number}: {reference}')
        self.assertGreaterEqual(seen, 18)


if __name__ == '__main__':
    unittest.main(verbosity=2)
