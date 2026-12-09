#!/usr/bin/env python3
"""Textes français du serveur à traduire (JSON sur la sortie) :
messages d'erreur (AppError, forbidden, conflict, notFound, proRequired, PricingError), msg()/plural(),
textes des notifications, libellés (label, hint, statusLabel…) et messages des schémas zod."""
import json, re, sys, glob

STR = r"'((?:[^'\\\n]|\\.)*)'"
PATTERNS = [
    rf"new AppError\(\s*'[A-Z_]+',\s*{STR}",
    rf"AppError\.(?:forbidden|conflict|notFound)\(\s*{STR}",
    rf"proRequired\(\s*[^,]+,\s*{STR}",

    rf"\b(?:title|body|label|hint|statusLabel|payLabel|message)\s*:\s*{STR}",
    rf"\.(?:min|max|regex|refine|length|email|url|uuid|int|positive|nonnegative)\([^()]*?,\s*{STR}\)",
    rf"\.refine\([^;]*?,\s*{STR}\s*\)",
    rf"(?:\?|:)\s*{STR}",  # ternaires dans les messages
]
HUMAN = re.compile(r"[A-Za-zÀ-ÿ]{2}")
FRENCH = re.compile(r"[àâäéèêëîïôöùûüçœÀÉÈ’]|\b(le|la|les|des|du|de|un|une|est|pas|vos|votre|pour|sur|avec|aucun|aucune|introuvable|en|et|au|aux|il|elle|ce|cette|sans|plus)\b", re.I)

ALWAYS = [  # textes donnés explicitement à traduire : msg(), plural(), T()
    rf"\b(?:msg|T)\(\s*{STR}",
    rf"\b(?:plural|pl)\(\s*[^,()]+(?:\([^()]*\))?,\s*{STR},\s*{STR}",
]
keys = set()
# Pages publiques (traduites par shared/i18n/pages.ts), consignes de l'IA et pages légales : à part
SKIP = ('storefront.page.ts', 'booking.page.ts', 'legal.pages.ts', 'assistant.ts', 'invoice-scan')
files = [f for f in glob.glob('src/**/*.ts', recursive=True)
         if not f.endswith('.spec.ts') and '/i18n/' not in f and '/admin/' not in f and not any(x in f for x in SKIP)]
for f in files:
    s = open(f, encoding='utf-8').read()
    for p in ALWAYS:
        for m in re.finditer(p, s, re.S):
            for g in m.groups():
                if g and HUMAN.search(g):
                    keys.add(g.replace("\\'", "'"))
    for p in PATTERNS:
        for m in re.finditer(p, s, re.S):
            for g in m.groups():
                if g is None: continue
                v = g.replace("\\'", "'")
                if HUMAN.search(v) and (FRENCH.search(v) or (' ' in v and v[:1].isupper())) and not v.startswith(('http', '/', 'SELECT', 'select')):
                    keys.add(v)
    # Tables de libellés : PAY_LABEL, STATUS_LABELS, DELIVERY_LABELS, PRO_FEATURE_LABELS, WEEKDAYS…
    for m in re.finditer(r"(?:[A-Z_]*LABELS?|WEEKDAYS)\b[^=\n]*=\s*([{\[].*?[}\]])\s*(?:as const)?;", s, re.S):
        for g in re.findall(STR, m.group(1)):
            v = g.replace("\\'", "'")
            if 'WEEKDAYS' in m.group(0)[:20] or HUMAN.search(v) and not re.fullmatch(r"[a-z_]+", v.replace(' ', '_')) or FRENCH.search(v):
                keys.add(v)
for extra in ['Propriétaire', 'Gérant', 'Vendeur / caissier', 'Comptable', 'Ressource']:
    keys.add(extra)
json.dump(sorted(keys), sys.stdout, ensure_ascii=False, indent=0)
