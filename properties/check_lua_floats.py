"""Require live precision, type and clamp mutants to break distinct Lua replay subsets."""
import os
from pathlib import Path
import shutil
import tempfile

from affine_history import measure
import float_plateau
import float_slots


def check(law, row, subset, filename, old, new, category, field=None):
    cases = [[case for case in law.probes(**row) if case[0] == subset]]
    with tempfile.TemporaryDirectory(dir='.') as tmp:
        for path in Path('../implementations/lua').glob('*.lua'):
            shutil.copy(path, tmp)
        command = f"{os.environ.get('LUA', 'lua')} {tmp}/worker.lua"
        if measure(command, cases)[subset]['counts'] != {'exact': 1}:
            raise ValueError('original failed', subset)
        source = Path(tmp) / filename
        text = source.read_text()
        if text.count(old) != 1:
            raise ValueError('mutation site changed', filename)
        source.write_text(text.replace(old, new))
        actual = measure(command, cases)[subset]
        if actual['counts'] != {category: 1}:
            raise ValueError(subset, actual)
        diff = actual["first"]["difference"]
        if diff.get("field") != field:
            raise ValueError(subset, diff)
        print(subset, category, field)


if __name__ == '__main__':
    row = float_slots.examples(1584101)[0]
    check(float_slots, row, 'adjacent', 'worker.lua', 'node.value = wire(node.value)',
          'node.value = wire(tonumber(string.format("%.14g", node.value)))',
          'replay:event', '.choice_nodes[0].value')
    check(float_slots, row, 'as_float', 'floats.lua',
          'assert(math.type(raw) == "float", "expected a float choice")',
          'raw = raw * 1.0', 'accepted-stale')
    check(float_plateau, float_plateau.examples(1583101)[0], 'half', 'floats.lua',
          'if x >= b then x = b end', '', 'replay:event', '.draws[0][1]')
