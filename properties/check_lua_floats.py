"""Require live precision, type and clamp mutants to break distinct Lua replay subsets."""
import os
from pathlib import Path
import shutil
import tempfile

from affine_history import measure
import float_plateau
import float_slots
import float_stream
import float_shrink
import float_product
import float_shape
import float_overflow
import float_thirds
import float_copy
import float_zero_search
import mixed_order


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
    check(float_slots, row, 'adjacent', 'float_wire.lua', 'node.value = wire(node.value)',
          'node.value = wire(tonumber(string.format("%.14g", node.value)))',
          'replay:event', '.choice_nodes[0].value')
    check(float_slots, row, 'as_float', 'floats.lua',
          'assert(math.type(raw) == "float", "expected a float choice")',
          'raw = raw * 1.0', 'accepted-stale')
    check(float_plateau, float_plateau.examples(1583101)[0], 'half', 'floats.lua',
          'if x >= b then x = b end', '', 'replay:event', '.draws[0][1]')
    stream = dict(exponent=0, ceiling=30, limit=100, seed=0, budget=3)
    check(float_stream, stream, 'single', 'floats.lua', 'if not r then return M.simplest(c) end',
          'if not r or c.min_value == c.max_value then return M.simplest(c) end',
          'generate:.choice_nodes', '.choice_nodes[1].value')
    check(float_stream, stream, 'fallback', 'floats.lua', 'half and (1 << m)-1',
          'half and (1 << m)', 'generate:.choice_nodes', '.choice_nodes[0].value')
    shrink = float_shrink.examples(1586101)[0]
    check(float_shrink, shrink, 'collision', 'float_shrink.lua',
          'observe(trial, "shrink", accepted)', 'observe(trial, "shrink", trial.verdict == "fail")',
          'shrink:.accepted', '.accepted')
    check(float_shrink, shrink, 'interior', 'float_shrink.lua',
          'for p = 10, 0, -1 do', 'for p = 9, 0, -1 do',
          'shrink:.choice_nodes', '.choice_nodes[0].value')
    product = dict(exponent=0, tail=True, negative=False, payload=1, depth=1, wide=53)
    check(float_product, product, 'lower', 'protocol.lua',
          'if a ~= a then return a end', 'if a ~= a then return 0 end',
          'replay:event', '.verdict')
    check(float_product, product, 'prefix', 'protocol.lua',
          'return #a - #b', 'return 0', 'replay:event', '.verdict')
    check(float_product, product, 'integer', 'protocol.lua',
          'if a == b then return 0 end', 'if a == b * 1.0 then return 0 end',
          'replay:event', '.verdict')
    shape = dict(exponent=0, negative=False, depth=1, suffix=True, tail=True, width=32)
    check(float_shape, shape, 'scalar-neighbour', 'protocol.lua',
          'a = {"integer", string.format("%.0f", a)}', 'b = tonumber(b[2])',
          'replay:event', '.verdict')
    check(float_shape, shape, 'wrapped-invalid', 'floats.lua',
          'assert(not small or (narrow(lo) == lo and narrow(hi) == hi), "inexact binary32 bound")',
          '', 'accepted-invalid')
    overflow = dict(exponent=1023, full=True, negative=True, depth=0, suffix=False, tail=False)
    check(float_overflow, overflow, 'negative32-equal', 'floats.lua',
          'x = a + scaled', 'x = raw < 0 and a or b',
          'replay:event', '.draws[0][1]')
    check(float_overflow, overflow, 'negative64-above', 'protocol.lua',
          'a = {"integer", string.format("%.0f", a)}', 'b = tonumber(b[2])',
          'replay:event', '.verdict')
    thirds = dict(exponent=128, reverse=False, depth=0, suffix=False, tail=False)
    check(float_thirds, thirds, 'two-zero', 'floats.lua',
          '(M.bits(raw) & mask) / mask', '(M.bits(raw) & mask) / (mask+1)',
          'replay:event', '.draws[0][1]')
    check(float_thirds, thirds, 'one-alias', 'floats.lua',
          'if p.lo_open then', 'if false then', 'replay:event', '.choice_nodes[0].constraints.min_value')
    copies = dict(exponent=0, depth=0, reverse=False, seed=0, budget=12)
    check(float_copy, copies, 'split', 'hegel.lua',
          'or x.smallest_nonzero_magnitude ~= y.smallest_nonzero_magnitude',
          '', 'generate:.choice_nodes', '.choice_nodes[0].value')
    signed = dict(width=32, power=1, eighths=12, budget=2, seed=0)
    check(float_zero_search, signed, 'positive', 'float_shrink.lua',
          'if not floats.valid(x,c) then', 'if x == 0 and bits(x) < 0 then return false end\n        if not floats.valid(x,c) then',
          'shrink:.choice_nodes', '.choice_nodes[0].value')
    mixed = dict(bits=65, negative=False, sign=False, payload=0, depth=0, compressed=False, width=32)
    check(mixed_order, mixed, 'lower', 'protocol.lua',
          'return -compare(b, a)', 'return compare(tonumber(a[2]), b)',
          'replay:event', '.verdict')
