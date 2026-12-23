"""Worker sets for archived campaigns that predate the Rattle registration."""
import json
from pathlib import Path


def workers_33(matrix):
    source = Path(__file__).parent / 'reports' / 'list-minima-matrix.json'
    original = set(json.loads(source.read_text())['workers'])
    keys = original | {'blood', 'clever', 'v'}
    if len(original) != 30 or len(keys) != 33 or not keys <= matrix['workers'].keys():
        raise ValueError('Missing historical worker in 33-path campaign')
    return keys
