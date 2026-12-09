#!/usr/bin/env python3
"""Textes à traduire d'une liste de fichiers : arguments de tr(...) / plural(...) et données const
traduites à l'affichage. Usage : i18n_keys.py fichiers... [--missing]  (JSON sur la sortie)"""
import json, re, sys, importlib.util
spec = importlib.util.spec_from_file_location('w', __file__.replace('i18n_keys.py', 'i18n_wrap.py'))
w = importlib.util.module_from_spec(spec); spec.loader.exec_module(w)

def call_spans(src, name):
    """(début, fin) des arguments de chaque appel name(...)."""
    for m in re.finditer(rf'\b{name}\(', src):
        depth, k = 1, m.end()
        while k < len(src) and depth:
            ch = src[k]
            if ch in '\'"':
                q = ch; k += 1
                while k < len(src) and src[k] != q:
                    if src[k] == '$' and src.startswith('${', k):
                        d = 1; k += 2
                        while d and k < len(src):
                            d += {'{': 1, '}': -1}.get(src[k], 0); k += 1
                        continue
                    k += 2 if src[k] == '\\' else 1
            elif ch in '([{': depth += 1
            elif ch in ')]}': depth -= 1
            k += 1
        yield m.end(), k

def keys_of(path):
    src = open(path, encoding='utf-8').read()
    raw = w.scan_literals(src)
    lits = []
    for lit in raw:
        if lits and src[lits[-1][1]:lit[0]].strip() == '' and src[lits[-1][1]:lit[0]]:
            ps, pe, pq, pparts = lits[-1]; lits[-1] = (ps, lit[1], pq, pparts + lit[3])
        else:
            lits.append(lit)
    spans = list(call_spans(src, 'tr')) + list(call_spans(src, 'plural'))
    out = set()
    for s, e, q, parts in lits:
        key, n = '', 0
        for kind, v in parts:
            if kind == 't': key += v
            else: key += '{%d}' % n; n += 1
        key = w.unescape(key, q)
        # premier niveau d'un appel tr/plural (pas dans une interpolation imbriquée)
        direct = any(a <= s < b and '(' not in re.sub(r'\([^()]*\)', '', src[a:s]) for a, b in spans)
        if direct:
            out.add(key)
        elif w.top_level_data(src, s) and n == 0 and w.HUMAN.search(key) and (' ' in key or key[:1].isupper()) \
                and not w.TECH.match(key) \
                and not re.search(r"(asset|source|author|license|art|route|perm|id|api|key)\s*:\s*$", src[max(0, s-60):s]):
            out.add(key)
    return out

if __name__ == '__main__':
    files = [a for a in sys.argv[1:] if not a.startswith('--')]
    keys = set()
    for f in files: keys |= keys_of(f)
    if '--missing' in sys.argv:
        import subprocess
        have = set(json.loads(subprocess.run(['dart', 'run', 'tool/i18n_dump.dart'], capture_output=True, text=True).stdout or '[]'))
        keys = keys - have
    json.dump(sorted(keys), sys.stdout, ensure_ascii=False, indent=0)
