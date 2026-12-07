#!/usr/bin/env python3
"""The patch list lives in patches/patches.list and nowhere else."""
import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
SCRIPTS = ['build.sh', 'verify.sh', 'update-oras-state.sh']
PATCH_FILE = re.compile(r'\$ROOT/patches/([A-Za-z0-9-]+\.patch)')


class PatchesList(unittest.TestCase):
    def test_list_names_existing_patches_in_order(self):
        names = [line.strip() for line in
                 (ROOT / 'patches' / 'patches.list').read_text(encoding='utf-8').splitlines()
                 if line.strip() and not line.strip().startswith('#')]
        self.assertEqual(names[0], 'backend.patch', 'backend.patch must stay first')
        for name in names:
            self.assertTrue((ROOT / 'patches' / name).is_file(), name)

    def test_scripts_load_the_list_instead_of_repeating_it(self):
        for script in SCRIPTS:
            text = (ROOT / 'scripts' / script).read_text(encoding='utf-8')
            self.assertIn('"$ROOT/patches/$patch_name"', text)
            listed = set(PATCH_FILE.findall(text)) - {'backend.patch'}
            self.assertEqual(listed, set(), f'{script} names patches outside patches.list')


if __name__ == '__main__':
    unittest.main(verbosity=2)
