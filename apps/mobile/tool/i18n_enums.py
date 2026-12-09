#!/usr/bin/env python3
"""Rend traduisibles les libellés des enums : final String label; → getter tr(_label)."""
import re, sys
FIELDS = {'label', 'description', 'hint', 'by', 'action', 'title', 'message', 'text', 'subtitle', 'short'}

def enum_bodies(src):
    for m in re.finditer(r'^enum (\w+)[^{]*\{', src, re.M):
        depth, k = 1, m.end()
        while depth:
            ch = src[k]
            if src.startswith('//', k):
                k = src.index('\n', k)
                continue
            if ch in '\'"':
                q = ch; k += 1
                while src[k] != q:
                    k += 2 if src[k] == '\\' else 1
            elif ch == '{': depth += 1
            elif ch == '}': depth -= 1
            k += 1
        yield m.start(), k

def fix(path):
    src = open(path, encoding='utf-8').read()
    n = 0
    for s, e in sorted(enum_bodies(src), reverse=True):
        body = src[s:e]
        new = body
        for f in FIELDS:
            if re.search(rf'^  final String {f};$', new, re.M) and re.search(rf'\bthis\.{f}\b', new):
                new = re.sub(rf'^  final String {f};$', f'  final String _{f};\n  String get {f} => tr(_{f});', new, flags=re.M)
                new = re.sub(rf'\bthis\.{f}\b', f'this._{f}', new)
                n += 1
        src = src[:s] + new + src[e:]
    if n:
        if 'core/i18n.dart' not in src and not path.endswith('core/i18n.dart'):
            depth = path.split('lib/', 1)[1].count('/')
            imp = ("import 'i18n.dart';\n" if path.split('lib/', 1)[1].startswith('core/') and depth == 1
                   else "import '" + '../' * depth + "core/i18n.dart';\n")
            m = list(re.finditer(r"^import [^\n]+\n", src, re.M))
            src = src[: m[-1].end()] + imp + src[m[-1].end():] if m else imp + src
        open(path, 'w', encoding='utf-8').write(src)
    print(path, n)

for p in sys.argv[1:]:
    fix(p)
