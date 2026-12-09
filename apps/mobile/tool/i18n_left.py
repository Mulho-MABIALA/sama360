#!/usr/bin/env python3
"""Textes affichés probablement oubliés : chaînes « humaines » hors tr()/plural() et hors données const."""
import importlib.util, re, sys
spec = importlib.util.spec_from_file_location('w', __file__.replace('i18n_left.py', 'i18n_wrap.py'))
w = importlib.util.module_from_spec(spec); spec.loader.exec_module(w)
data = '--data' in sys.argv
for p in [a for a in sys.argv[1:] if not a.startswith('--')]:
    src = open(p, encoding='utf-8').read()
    for s, e, q, parts in w.scan_literals(src):
        before = src[max(0, s - 200):s]
        if re.search(r'\b(tr|plural)\([^()]*$', before): continue
        text = ''.join(v for k, v in parts if k == 't')
        if not re.search(r'[a-zA-ZÀ-ÿ]{3}', text): continue
        if not (' ' in text.strip() or re.search(r'[À-ÿ]', text) or text[:1].isupper()): continue
        if w.TECH.match(text.strip()) or text.startswith(('assets/', 'http', 'package:', 'dart:', '../')): continue
        if re.search(r"(Key|import|RegExp|asset|source|author|license|art|route|perm|api|key|id|getString|setString|debugPrint|DateFormat|fontFamily)\W*$", before.rstrip()[-40:]): continue
        if re.match(r"^[dMyEHm ,:/'.]+$", text): continue
        if w.top_level_data(src, s) != data: continue
        print(f"{p}:{src.count(chr(10), 0, s) + 1}: {src[s:e][:130]}")
