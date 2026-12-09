"""Régénère src/shared/i18n/en.ts depuis tools/i18n_en.json (clé = texte français exact)."""
import json, pathlib
root = pathlib.Path(__file__).resolve().parent.parent
m = json.loads((root / 'tools/i18n_en.json').read_text(encoding='utf-8'))
q = lambda s: "'" + s.replace('\\', '\\\\').replace("'", "\\'").replace('\n', '\\n') + "'"
out = ["/** Anglais du serveur : clé = texte français exact. Généré par tools/i18n_build.py depuis tools/i18n_en.json. */",
       "export const EN: Record<string, string> = {"]
out += [f"  {q(fr)}: {q(en)}," for fr, en in sorted(m.items()) if en != fr]
out.append("};\n")
(root / 'src/shared/i18n/en.ts').write_text('\n'.join(out), encoding='utf-8')
print(len(out) - 3, 'entrées')
