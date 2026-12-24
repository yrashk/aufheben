"""Check an expanded entry index against a previously published JSON file."""
import argparse
import json
from pathlib import Path


def retained(old,new):
    for key in ('revision','hegeltest','libhegel'):
        if old[key]!=new[key]:
            raise ValueError(key)
    for path,catalog in old['functions'].items():
        for name,source in catalog.items():
            if source!=new['functions'][path][name]:
                raise ValueError((path,name,'source changed'))
    count = 0
    for name,law in old['laws'].items():
        expanded = new['laws'][name]
        for key in ('seed','sha256'):
            if law[key]!=expanded[key]:
                raise ValueError((name,key))
        if list(law['subsets'])!=list(expanded['subsets']):
            raise ValueError((name,'subsets'))
        for step,indices in law['subsets'].items():
            current = expanded['subsets'][step]
            for i,(a,b) in enumerate(zip(indices,current,strict=True)):
                for path,catalog in old['functions'].items():
                    expected = set(law['profiles'][a][path])
                    actual = set(expanded['profiles'][b][path])
                    if expected!=actual.intersection(catalog):
                        raise ValueError((name,step,i,path,'entries changed'))
                    count += 1
    return count


if __name__=='__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('previous',type=Path)
    args = parser.parse_args()
    current = Path(__file__).parent/'reports/python-history-surface.json'
    print(retained(json.loads(args.previous.read_text()),json.loads(current.read_text())),
          'unchanged entry sets on the previous inventory')
