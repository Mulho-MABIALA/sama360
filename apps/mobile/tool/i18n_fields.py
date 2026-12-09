#!/usr/bin/env python3
"""Rend traduisibles des champs texte d'une classe à instances const.
Usage : i18n_fields.py fichier.dart Classe champ1,champ2 [Classe2 champs ...]
final String titre;  →  final String _titre;  String get titre => tr(_titre);
Le constructeur garde la même signature (initialiseur _titre = titre)."""
import re, sys

def class_span(src, name):
    m = re.search(rf'^class {name}\b[^{{]*\{{', src, re.M)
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
    return m.start(), k

def convert(body, name, fields):
    inits = []
    for f in fields:
        m = re.search(rf'^  final String(\??) {f};[^\n]*$', body, re.M)
        assert m, (name, f)
        q = m.group(1)
        getter = (f'  String get {f} => tr(_{f});' if not q
                  else f'  String? get {f} => _{f} == null ? null : tr(_{f}!);')
        body = body[:m.start()] + f'  final String{q} _{f};\n{getter}' + body[m.end():]
        # constructeur
        cm = re.search(rf'const {name}\(', body)
        start = cm.end()
        depth, k = 1, start
        while depth:
            if body[k] == '(': depth += 1
            elif body[k] == ')': depth -= 1
            k += 1
        params = body[start:k - 1]
        named_start = params.find('{')
        pm = re.search(rf'(required\s+)?this\.{f}\b(\s*=\s*[^,}}]+)?', params)
        assert pm, (name, f)
        if named_start >= 0 and pm.start() > named_start:
            # paramètre nommé privé (Dart ≥ 3.12) : l'appelant écrit toujours « f: »
            params = params[:pm.start()] + f"{pm.group(1) or ''}this._{f}{pm.group(2) or ''}" + params[pm.end():]
        else:
            params = params[:pm.start()] + f'this._{f}' + params[pm.end():]
        body = body[:start] + params + body[k - 1:]
    if inits:
        cm = re.search(rf'const {name}\(', body)
        depth, k = 1, cm.end()
        while depth:
            if body[k] == '(': depth += 1
            elif body[k] == ')': depth -= 1
            k += 1
        rest = body[k:]
        if rest.lstrip().startswith(':'):
            i = k + rest.index(':') + 1
            body = body[:i] + ' ' + ', '.join(inits) + ',' + body[i:]
        else:
            body = body[:k] + ' : ' + ', '.join(inits) + body[k:]
    return body

path = sys.argv[1]
src = open(path, encoding='utf-8').read()
args = sys.argv[2:]
for name, fl in zip(args[::2], args[1::2]):
    s, e = class_span(src, name)
    src = src[:s] + convert(src[s:e], name, fl.split(',')) + src[e:]
if 'i18n.dart' not in src:
    depth = path.split('lib/', 1)[1].count('/')
    imp = "import '" + '../' * depth + "core/i18n.dart';\n"
    m = list(re.finditer(r"^import [^\n]+\n", src, re.M))
    src = src[: m[-1].end()] + imp + src[m[-1].end():]
open(path, 'w', encoding='utf-8').write(src)
