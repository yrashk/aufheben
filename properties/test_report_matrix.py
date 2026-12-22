import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from report_matrix import h, prepare


class SupplementalReports(unittest.TestCase):
    def test_reject_different_or_missing_oracle(self):
        versions = dict(hegeltest=h.__version__, libhegel=h._native.version())
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "report.json"
            for field in versions:
                for value in (None, "other"):
                    data = dict(versions, examples=[])
                    data[field] = value
                    path.write_text(json.dumps(data))
                    with self.assertRaisesRegex(ValueError, "different oracle"):
                        prepare([path])
