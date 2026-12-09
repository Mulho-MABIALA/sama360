#!/usr/bin/env python3
"""Écrit lib/l10n/<fichier>.dart depuis un JSON {français: anglais}.
Usage : i18n_build.py traductions.json lib/l10n/en_core.dart enCore "commentaire" [clés.json]
Avec clés.json, ne garde que les clés encore utilisées (plus les valeurs venues du serveur listées dans EXTRA)."""
import json, re, sys
EXTRA = {'Propriétaire', 'Gérant', 'Vendeur', 'Comptable', 'Sénégal', "Côte d'Ivoire", 'Congo'}
src, out, var, comment = sys.argv[1:5]
m = json.load(open(src, encoding='utf-8'))
keys = set(json.load(open(sys.argv[5], encoding='utf-8'))) | EXTRA if len(sys.argv) > 5 else None

def q(s):
    if '\\u' not in s:
        s = s.replace('\\', '\\\\')
    return "'" + s.replace("'", "\\'").replace('$', '\\$').replace('\n', '\\n') + "'"

lines = [f'// {comment}', '// Clé = texte français exact du code ; valeur = traduction anglaise.', '', f'const {var} = <String, String>{{']
for fr in sorted(m):
    en = m[fr]
    if keys is not None and fr not in keys:
        continue
    if set(re.findall(r'\{\d\}', fr)) != set(re.findall(r'\{\d\}', en)):
        sys.exit(f'Variables différentes : {fr!r} → {en!r}')
    if en != fr:
        lines.append(f'  {q(fr)}: {q(en)},')
lines.append('};\n')
open(out, 'w', encoding='utf-8').write('\n'.join(lines))
print(out, len(lines) - 5, 'entrées')
