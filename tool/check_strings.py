#!/usr/bin/env python3
"""Checks that every UI string key used in lib/ exists in both
strings_ar.dart and strings_en.dart, and that no key is duplicated.
Usage: python3 tool/check_strings.py  (exit code 1 on problems)"""
import re, sys, pathlib

root = pathlib.Path(__file__).resolve().parent.parent
lib = root / 'lib'

def load(name):
    text = (lib / 'core' / 'l10n' / name).read_text(encoding='utf-8')
    keys = re.findall(r"^\s*'([A-Za-z0-9_]+)'\s*:", text, re.M)
    return keys

ar, en = load('strings_ar.dart'), load('strings_en.dart')
problems = []
for name, keys in (('ar', ar), ('en', en)):
    seen = set()
    for k in keys:
        if k in seen:
            problems.append(f'duplicate key in {name}: {k}')
        seen.add(k)

used = set()
dynamic_prefixes = {
    'cat_': ['rent','electricity','internet','water','gas','phone','cleaning','maintenance','furniture','other'],
    'role_': ['resident','manager','buildingOwner','platformOwner'],
    'ms_': ['open','in_progress','done','rejected'],
    'prio_': ['low','normal','urgent'],
    'pay_': ['instapay','wallet','cash','bank'],
    'f_': ['all','due','paid'],
    'mode_': ['each','split','custom'],
}
for p in lib.rglob('*.dart'):
    if p.name.startswith('strings_'):
        continue
    src = p.read_text(encoding='utf-8')
    used.update(re.findall(r"\.tf?\(\s*'([A-Za-z0-9_]+)'", src))
    # keys chosen with a ternary: context.t(x ? 'a' : 'b')
    for m in re.finditer(r"\.tf?\(([^;]{0,200}?)\)", src):
        used.update(re.findall(r"'([a-z][A-Za-z0-9_]+)'", m.group(1)))
    # explicit lists of keys
    used.update(re.findall(r"LoginResult\.fail\('([A-Za-z0-9_]+)'\)", src))
for pre, vals in dynamic_prefixes.items():
    used.update(pre + v for v in vals)

# strings that are not keys (values, ids) picked up by the ternary scan
ignore = {'pending','approved','instapay','wallet','cash','building','compound','low','normal','urgent','resident','income','expense','other','rent','each','split','announcement','reminder','ar','en','none','due','clear','day','total','tpl','users','n','name','amount','apt'}
ar_set, en_set = set(ar), set(en)
for k in sorted(used):
    if k in ar_set and k in en_set:
        continue
    if k in ignore and k not in ar_set and k not in en_set:
        continue
    if k not in ar_set:
        problems.append(f'missing in ar: {k}')
    if k not in en_set:
        problems.append(f'missing in en: {k}')
for k in sorted(ar_set ^ en_set):
    problems.append(f'only in one file: {k}')

print(f'keys: ar={len(ar)} en={len(en)} used={len(used)}')
for x in problems:
    print(x)
sys.exit(1 if problems else 0)
