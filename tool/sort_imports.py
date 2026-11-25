#!/usr/bin/env python3
"""Sorts the import block of every Dart file in lib/ and test/:
dart: first, then package:, then relative, each group A→Z, blank line between."""
import pathlib, re, sys
root = pathlib.Path(__file__).resolve().parent.parent
changed = 0
for p in list((root / 'lib').rglob('*.dart')) + list((root / 'test').rglob('*.dart')):
    lines = p.read_text(encoding='utf-8').split('\n')
    idx = [i for i, l in enumerate(lines) if re.match(r"^import '[^']+'( (hide|show|as) [^;]+)?;$", l)]
    if not idx:
        continue
    first, last = idx[0], idx[-1]
    block = lines[first:last + 1]
    if any(l.strip() and not l.startswith('import ') for l in block):
        continue  # comments or other code between imports: leave it alone
    imps = sorted({l for l in block if l.startswith('import ')})
    groups = [[l for l in imps if l.startswith("import 'dart:")],
              [l for l in imps if l.startswith("import 'package:")],
              [l for l in imps if not l.startswith("import 'dart:") and not l.startswith("import 'package:")]]
    out = []
    for g in groups:
        if g:
            if out:
                out.append('')
            out.extend(g)
    if out != block:
        lines[first:last + 1] = out
        p.write_text('\n'.join(lines), encoding='utf-8')
        changed += 1
print(f'imports sorted in {changed} files')
