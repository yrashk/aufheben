"""Compare archived Lua diagnostics across edits that move source lines."""
import re


def stable_diagnostics(value):
    if isinstance(value, list):
        return [stable_diagnostics(item) for item in value]
    if not isinstance(value, dict):
        return value
    result = {key: stable_diagnostics(item) for key, item in value.items()}
    if value.get('category') in ('worker', 'replay:error') and isinstance(value.get('error'), str):
        result['error'] = re.sub(r'^((?:.*/)?(?:hegel|protocol)\.lua):[0-9]+: ',
                                 r'\1: ', value['error'])
    return result
