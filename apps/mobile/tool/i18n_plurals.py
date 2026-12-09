#!/usr/bin/env python3
"""'${n} article${n > 1 ? 's' : ''}' → (n > 1 ? tr('{0} articles', [n]) : tr('{0} article', [n]))"""
import re, sys
LIT = re.compile(r"(?<![\w'])'((?:[^'\\\n$]|\\.|\$\{(?:[^{}'\n]|'s'|''|\{[^{}]*\})*\}|\$\w+)*)'")
SUF = re.compile(r"^\s*(.+?)\s*\?\s*'s'\s*:\s*''\s*$")

def convert(body):
    segs = re.findall(r"\$\{((?:[^{}]|\{[^{}]*\})*)\}|\$(\w+)|((?:[^$\\]|\\.)+)", body)
    cond, one, many, args = None, '', '', []
    for ex, simple, text in segs:
        if text:
            one += text; many += text; continue
        e = ex or simple
        m = SUF.match(e) if ex else None
        if m:
            if cond and cond != m.group(1): return None
            cond = m.group(1); many += 's'; continue
        if "'" in e: return None
        if e in args: idx = args.index(e)
        else: idx = len(args); args.append(e)
        one += '{%d}' % idx; many += '{%d}' % idx
    if not cond or not re.search(r'[A-Za-zÀ-ÿ]{3}', one): return None
    a = (', [' + ', '.join(args) + ']') if args else ''
    return f"({cond} ? tr('{many}'{a}) : tr('{one}'{a}))"

for p in sys.argv[1:]:
    src = open(p, encoding='utf-8').read(); n = 0
    out, last = [], 0
    for m in LIT.finditer(src):
        if "? 's' : ''" not in m.group(1): continue
        after = src[m.end():m.end()+200].lstrip(); before = src[max(0,m.start()-200):m.start()].rstrip()
        if after.startswith("'") or before.endswith("'"): continue
        new = convert(m.group(1))
        if not new: continue
        out.append(src[last:m.start()]); out.append(new); last = m.end(); n += 1
    out.append(src[last:])
    if n:
        src = ''.join(out)
        if 'i18n.dart' not in src:
            rel = p.split('lib/', 1)[1]; d = rel.count('/')
            imp = "import '" + '../' * d + "core/i18n.dart';\n"
            ms = list(re.finditer(r"^import [^\n]+\n", src, re.M)); src = src[:ms[-1].end()] + imp + src[ms[-1].end():]
        open(p, 'w', encoding='utf-8').write(src)
    print(p, n)
