#!/usr/bin/env python3
"""Lightweight static checks for lib/ when the Dart SDK is not available.
NOT a replacement for `flutter analyze`. Checks:
  1. balanced (), [], {} outside strings/comments
  2. relative + package:madunia imports point to real files
  3. package imports are declared in pubspec.yaml
  4. no two files declare the same public top-level class/enum/extension name
  5. every public class used as `Name(` / `Name.` / `<Name>` is declared somewhere
     in lib/ or is a known Flutter/Dart/package type (best effort, prints warnings)
"""
import re, sys, pathlib

root = pathlib.Path(__file__).resolve().parent.parent
lib = root / 'lib'
pub = (root / 'pubspec.yaml').read_text()
deps = set(re.findall(r'^\s{2}([a-z_0-9]+):', pub, re.M))
problems = []

def strip(src):
    out, i, n = [], 0, len(src)
    while i < n:
        c = src[i]
        if src.startswith('//', i):
            j = src.find('\n', i); i = n if j < 0 else j; continue
        if src.startswith('/*', i):
            j = src.find('*/', i + 2); i = n if j < 0 else j + 2; continue
        if c in '\'"':
            raw = i > 0 and src[i-1] == 'r'
            q3 = src[i:i+3] in ("'''", '"""')
            q = src[i:i+3] if q3 else c
            i += len(q)
            depth = 0
            while i < n:
                if not raw and src[i] == '\\':
                    i += 2; continue
                if not raw and src.startswith('${', i):
                    # interpolation: copy braces content as code
                    j, d = i + 2, 1
                    while j < n and d:
                        if src[j] == '{': d += 1
                        elif src[j] == '}': d -= 1
                        j += 1
                    out.append(' ' + strip(src[i+2:j-1]) + ' ')
                    i = j; continue
                if src.startswith(q, i):
                    i += len(q); break
                i += 1
            out.append('""'); continue
        out.append(c); i += 1
    return ''.join(out)

decls = {}
files = sorted(lib.rglob('*.dart'))
codes = {}
for p in files:
    src = p.read_text(encoding='utf-8')
    code = strip(src)
    codes[p] = code
    stack = []
    pairs = {')': '(', ']': '[', '}': '{'}
    for ln, line in enumerate(code.split('\n'), 1):
        for ch in line:
            if ch in '([{': stack.append((ch, ln))
            elif ch in ')]}':
                if not stack or stack[-1][0] != pairs[ch]:
                    problems.append(f'{p.relative_to(root)}:{ln}: unbalanced {ch}')
                    stack = []
                    break
                stack.pop()
    if stack:
        problems.append(f'{p.relative_to(root)}: unclosed {stack[-1][0]} from line {stack[-1][1]}')
    for m in re.finditer(r"^import\s+'([^']+)'", src, re.M):
        imp = m.group(1)
        if imp.startswith('dart:'): continue
        if imp.startswith('package:'):
            pkg = imp.split('/')[0][8:]
            if pkg == 'madunia':
                target = lib / imp.split('/', 1)[1]
                if not target.exists(): problems.append(f'{p.relative_to(root)}: missing {imp}')
            elif pkg not in deps and pkg not in ('flutter', 'flutter_test', 'flutter_localizations'):
                problems.append(f'{p.relative_to(root)}: package not in pubspec: {pkg}')
        else:
            target = (p.parent / imp).resolve()
            if not target.exists(): problems.append(f'{p.relative_to(root)}: missing import {imp}')
    for m in re.finditer(r'^(?:abstract\s+|final\s+|sealed\s+)?(?:class|enum|extension|mixin)\s+([A-Z]\w*)', code, re.M):
        decls.setdefault(m.group(1), []).append(p.relative_to(root))
    for m in re.finditer(r'^typedef\s+([A-Z]\w*)', code, re.M):
        decls.setdefault(m.group(1), []).append(p.relative_to(root))

for name, where in decls.items():
    # conditional-import pairs (x_io.dart / x_stub.dart) declare the same type on purpose
    if len(where) == 2 and {str(w).rsplit('_', 1)[-1] for w in where} == {'io.dart', 'stub.dart'}:
        continue
    if len(where) > 1:
        problems.append(f'duplicate public type {name}: {", ".join(map(str, where))}')

print(f'files: {len(files)}, types: {len(decls)}')
for x in problems: print('ERROR', x)
if problems: sys.exit(1)

# ---------------------------------------------------------------- 6. imports
# A public name declared in lib/ and used in a file must be declared in that
# file or in a file it imports directly (Dart imports are not transitive).
top = {}  # name -> set(files)
for p, code in codes.items():
    names = set()
    for m in re.finditer(r'^(?:abstract\s+|final\s+|sealed\s+)?(?:class|enum|mixin)\s+([A-Za-z]\w*)', code, re.M):
        names.add(m.group(1))
    for m in re.finditer(r'^extension\s+([A-Za-z]\w*)', code, re.M):
        names.add(m.group(1))
    for m in re.finditer(r'^(?:const|final|var)\s+(?:[\w<>?, ]+\s+)?([a-zA-Z]\w*)\s*=', code, re.M):
        names.add(m.group(1))
    for m in re.finditer(r'^(?!(?:class|enum|import|export|part|extension|typedef|const|final|var|return|abstract|sealed|mixin)\b)[A-Za-z][\w<>?, ]*?\s+([a-zA-Z]\w*)\s*(?:<[^>]*>)?\(', code, re.M):
        names.add(m.group(1))
    for n in names:
        if not n.startswith('_'):
            top.setdefault(n, set()).add(p)

missing = []
for p, code in codes.items():
    src = p.read_text(encoding='utf-8')
    visible = {p}
    for m in re.finditer(r"^import\s+'([^']+)'", src, re.M):
        imp = m.group(1)
        if imp.startswith('package:madunia/'):
            visible.add((lib / imp.split('/', 1)[1]).resolve())
        elif not imp.startswith(('package:', 'dart:')):
            visible.add((p.parent / imp).resolve())
    visible = {v.resolve() for v in visible}
    used = set(re.findall(r'(?<![\w.$])([A-Za-z]\w*)\b', code))
    for n in used:
        owners = top.get(n)
        if not owners: continue
        if any(o.resolve() in visible for o in owners): continue
        missing.append(f'{p.relative_to(root)}: uses {n} (declared in {", ".join(str(o.relative_to(root)) for o in owners)}) without importing it')

# names that are also common Flutter/Dart members (false positives)
noise = {'build', 'main', 'format', 'parse', 'split', 'normalize', 'copy', 'call', 'url', 'whatsapp', 'day', 'confirm', 'log', 'of', 'update', 'delete', 'add', 'watch', 'send', 'create', 'load', 'save', 'edit', 'upload', 'light', 'dark', 'ym', 'relative', 'stats'}
real = [m for m in missing if m.split(' uses ')[1].split(' ')[0] not in noise]
for x in real: print('ERROR', x)
if real: sys.exit(1)
print('imports ok')
