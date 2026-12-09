#!/usr/bin/env python3
"""Entoure de tr(...) les textes affichés d'un fichier Dart (traduction de l'app).

Usage : python3 tool/i18n_wrap.py lib/features/x/a.dart [...]
  --dry   : montre ce qui serait changé, sans écrire
  --keys  : écrit les textes trouvés (clés du dictionnaire) dans /tmp/i18n_keys.txt

Seuls les textes « humains » sont pris : dans Text(...), labelText:, hintText:, tooltip:, title:,
label:, showInfo(context, ...), les retours de fonctions (=> '...'), les branches de ternaires…
Les valeurs techniques (routes, clés, valeurs d'API, chemins) sont laissées telles quelles.
Les interpolations deviennent {0}, {1}… : 'Bonjour $nom' → tr('Bonjour {0}', [nom]).
Les déclarations const de haut niveau (listes de données) sont laissées : on traduit à l'affichage.
"""
import json
import re
import subprocess
import sys

NAMED = (
    'text|labelText|hintText|helperText|errorText|prefixText|suffixText|counterText|tooltip|title|subtitle|'
    'label|message|hint|semanticsLabel|semanticLabel|emptyText|placeholder|description|summary|body|header|'
    'caption|actionLabel|confirmLabel|cancelLabel|okLabel|heading|subtitleText|help|detail|intro|question|'
    'cta|button|buttonLabel|empty|emptyTitle|emptyMessage|reason|note|badge|unit|tag|value|action|confirm|helpText|saveText|cancelText|confirmText|fieldLabelText|prefix|intro|okText|done|success'
)
CTX = [
    re.compile(r'(?:Text|SelectableText|AutoSizeText)\(\s*$'),
    re.compile(r'\b(?:' + NAMED + r')\s*:\s*$'),
    re.compile(r'\b(?:showInfo|showSuccess|showWarning|snack|toast)\(\s*context\s*,\s*$'),
    re.compile(r'\bshowInfo\(\s*[a-zA-Z_.]+\s*,\s*$'),
    re.compile(r'=>\s*$'),
    re.compile(r'\breturn\s*$'),
    re.compile(r'(?<![\w\'")\]}])\?\s*$'),  # cond ? 'A'
    re.compile(r'[\w\'")\]]\s*\?\s*$'),  # x ? 'A'
    re.compile(r'[\w\'")\]]\s+:\s*$'),  # ... : 'B'  (ternaire, avec espace avant)
    re.compile(r'\?\?\s*$'),  # x ?? 'défaut'
    re.compile(r'(?<![\w)\]])\s*\[\s*$'),  # premier élément d'une liste
    re.compile(r'\(\s*$'),  # premier argument : Exception('...'), Pill('...'), f('...')
    re.compile(r',\s*$'),  # argument suivant positionnel
    re.compile(r'\+\s*$'),  # concaténation
    re.compile(r'=\s*$'),  # x = '...'
]
# Contextes à ne jamais toucher (le texte n'est pas affiché tel quel)
NEVER = re.compile(
    r'(?:\bKey|ValueKey|ObjectKey|PageStorageKey|GlobalObjectKey|RegExp|Uri\.parse|Uri\.https?|Uri|debugPrint|print|log|'
    r'\.push|\.go|\.replace|\.pushReplacement|\.goNamed|getString|setString|getBool|setBool|getInt|setInt|getStringList|'
    r'setStringList|remove|containsKey|Image\.asset|AssetImage|SvgPicture\.asset|Icon|DateFormat|NumberFormat|'
    r'jsonDecode|jsonEncode|split|join|replaceAll|replaceFirst|startsWith|endsWith|contains|indexOf|padLeft|'
    r'padRight|tr|plural|post|get|put|patch|delete|query|matchesGoldenFile|Locale|Logger|assert|throwIf|'
    r'TextStyle|fontFamily|fontFamilyFallback|launchUrl|openUrl|canLaunch|ShareParams|share|Share\.share|Clipboard|'
    r'MethodChannel|EventChannel|Platform|Intl\.|initializeDateFormatting|SharedPreferences|Hive|box|'
    r'emit|on|listen|copyWith|fromJson|toJson|values\.byName|byName|parse|tryParse)\s*\(\s*$'
)
HUMAN = re.compile(r"[A-Za-zÀ-ÿ]")
TECH = re.compile(r"^(?:[dMyEHmsaj ,:/'.-]+|[a-z0-9_.:/#@*+-]+|[A-Z0-9_]+|https?://.*|/.*|.*\.(?:png|jpg|svg|json|pdf|csv|xlsx|dart|ttf|webp))$")


def scan_literals(src):
    """(début, fin, quote, morceaux) des chaînes simples ; morceaux = [('t', texte) | ('e', expr)]."""
    out, i, n = [], 0, len(src)
    while i < n:
        c = src[i]
        if src.startswith('//', i):
            i = src.find('\n', i)
            i = n if i < 0 else i
            continue
        if src.startswith('/*', i):
            j = src.find('*/', i + 2)
            i = n if j < 0 else j + 2
            continue
        if c in '\'"':
            raw = i > 0 and src[i - 1] == 'r' and (i < 2 or not (src[i - 2].isalnum() or src[i - 2] == '_'))
            if src.startswith(c * 3, i):  # chaîne sur plusieurs lignes : on saute
                j = src.find(c * 3, i + 3)
                i = n if j < 0 else j + 3
                continue
            j, parts, buf, bad = i + 1, [], '', False
            while j < n and src[j] != c:
                if src[j] == '\n':
                    bad = True
                    break
                if src[j] == '\\' and not raw:
                    buf += src[j : j + 2]
                    j += 2
                    continue
                if src[j] == '$' and not raw:
                    if src.startswith('${', j):
                        depth, k = 1, j + 2
                        while k < n and depth:
                            if src[k] == '{':
                                depth += 1
                            elif src[k] == '}':
                                depth -= 1
                            elif src[k] in '\'"':
                                bad = True
                            k += 1
                        parts.append(('t', buf))
                        parts.append(('e', src[j + 2 : k - 1]))
                        buf, j = '', k
                        continue
                    m = re.match(r'\$([A-Za-z_][A-Za-z0-9_]*)', src[j:])
                    if m:
                        parts.append(('t', buf))
                        parts.append(('e', m.group(1)))
                        buf, j = '', j + len(m.group(0))
                        continue
                buf += src[j]
                j += 1
            parts.append(('t', buf))
            if not raw and not bad:
                out.append((i, j + 1, c, [p for p in parts if p[1] != '' or p[0] == 'e']))
            i = j + 1
            continue
        i += 1
    return out


def unescape(s, quote):
    return (
        s.replace('\\' + quote, quote)
        .replace("\\'", "'")
        .replace('\\"', '"')
        .replace('\\n', '\n')
        .replace('\\$', '$')
        .replace('\\\\', '\\')
    )


def top_level_data(src, pos):
    """Le texte est-il dans une déclaration const/final de haut niveau, ou static const/final (données) ?"""
    lines = src[:pos].split('\n')
    decl = None
    for ln in reversed(lines[:-1] + [lines[-1]]):
        if ln[:1] and ln[:1] not in (' ', '\t', '}', ')', ']', '/'):
            decl = ln
            break
    if decl is None:
        return False
    if re.match(r'(const|final)\s', decl):
        return True
    if decl.startswith('enum '):
        # constantes de l'enum : avant le premier « ; » de son corps
        start = src.rfind(decl, 0, pos)
        depth, k = 0, src.find('{', start)
        while k < pos:
            ch = src[k]
            if src.startswith('//', k):
                k = src.find('\n', k)
                continue
            if ch in '\'"':
                q = ch
                k += 1
                while k < pos and src[k] != q:
                    k += 2 if src[k] == '\\' else 1
            elif ch in '([{':
                depth += 1
            elif ch in ')]}':
                depth -= 1
            elif ch == ';' and depth == 1:
                break
            k += 1
        if k >= pos:
            return True
    if re.match(r'(abstract\s+|sealed\s+|final\s+)?(class|enum|extension|mixin)\b', decl):
        for ln in reversed(lines):
            if re.match(r'^  [^ }\])/]', ln):
                return bool(re.match(r'^  static (const|final)\s', ln))
    return False


def wrap_file(path, dry=False, keys=None):
    src = open(path, encoding='utf-8').read()
    raw = scan_literals(src)
    # Chaînes voisines ('a ' 'b') : une seule phrase, une seule clé
    lits, groups = [], {}
    for lit in raw:
        if lits and src[lits[-1][1] : lit[0]].strip() == '' and src[lits[-1][1] : lit[0]] != '':
            ps, pe, pq, pparts = lits[-1]
            groups.setdefault(ps, [lits[-1]]).append(lit)
            lits[-1] = (ps, lit[1], pq, pparts + lit[3])
        else:
            lits.append(lit)
    edits, skipped = [], []
    for s, e, q, parts in lits:
        before = src[max(0, s - 120) : s]
        before_line = before.split('\n')[-1] if '\n' in before else before
        ctx = before.rstrip()
        # Déjà traduit, ou concaténation de chaînes voisines
        if re.search(r'\btr\(\s*$', before) or re.search(r'\bplural\([^()]*$', before):
            continue
        if re.search(r'[\'"]\s*$', before):
            continue
        after = src[e : e + 300].lstrip()
        if after.startswith(("'", '"', '=>', '||', '&&')) or re.search(r'(\|\||&&|\bcase)\s*$', before):
            continue  # concaténation implicite, motif de switch, condition
        text = ''.join(p[1] for p in parts if p[0] == 't')
        if not HUMAN.search(text):
            continue
        full = ''.join(p[1] if p[0] == 't' else '{}' for p in parts)
        if TECH.match(full.strip()) or full.strip() in ('', '{}'):
            continue
        # « humain » : une espace, une majuscule au début, ou un accent
        if not (' ' in full or full[:1].isupper()):
            continue
        if re.search(r'fontFamily(Fallback)?\s*:\s*\[?[^\]]*$', before):
            continue
        if re.search(r'(headers\[[^\]]*\]\s*=|headers\[|putIfAbsent\(|toString\(\)\s*=>|\.extra\[|headers:\s*\{[^}]*)\s*$', before):
            continue  # en-têtes HTTP, toString : pas du texte affiché
        if NEVER.search(before + '\n'):
            continue
        if not any(c.search(before) for c in CTX):
            continue
        if before_line.lstrip().startswith(('import ', 'export ', 'part ', '@')):
            continue
        # Valeur par défaut d'un paramètre ({this.x = '...'}) : doit rester constante
        if re.search(r'(\bthis\.\w+|[{,(]\s*(required\s+)?[\w<>?]+\s+\w+)\s*=\s*$', before_line) or (
            re.search(r'^\s*[\w<>?]+\s+\w+\s*=\s*$', before_line) and after.startswith((',', ')', '}'))
        ):
            skipped.append((path, src.count('\n', 0, s) + 1, src[s:e], 'valeur par défaut'))
            continue
        if top_level_data(src, s):
            skipped.append((path, src.count('\n', 0, s) + 1, src[s:e], 'données const'))
            continue
        # Clé et arguments
        args, key = [], ''
        for kind, v in parts:
            if kind == 't':
                key += v
            else:
                key += '{%d}' % len(args)
                args.append(v)
        if s in groups:
            pieces, n = [], 0
            for k, (ps, pe, pq, pparts) in enumerate(groups[s]):
                body = ''
                for kind, v in pparts:
                    if kind == 't':
                        body += v
                    else:
                        body += '{%d}' % n
                        n += 1
                sep = src[groups[s][k - 1][1] : ps] if k else ''
                pieces.append(sep + pq + body + pq)
            new = 'tr(' + ''.join(pieces) + (', [' + ', '.join(args) + ']' if args else '') + ')'
        else:
            new = 'tr(' + q + key + q + (', [' + ', '.join(args) + ']' if args else '') + ')'
        edits.append((s, e, new))
        if keys is not None:
            keys.add(unescape(key, q))
    if not dry and edits:
        for s, e, new in sorted(edits, reverse=True):
            src = src[:s] + new + src[e:]
        if "import '" in src and 'core/i18n.dart' not in src:
            depth = path.split('lib/', 1)[1].count('/')
            imp = "import '" + '../' * depth + "core/i18n.dart';\n"
            if path.endswith('lib/core/i18n.dart'):
                imp = ''
            elif '/core/' in path and path.split('lib/', 1)[1].startswith('core/') and depth == 1:
                imp = "import 'i18n.dart';\n"
            m = list(re.finditer(r"^import [^\n]+\n", src, re.M))
            if m and imp:
                src = src[: m[-1].end()] + imp + src[m[-1].end() :]
        open(path, 'w', encoding='utf-8').write(src)
    return edits, skipped


# ---------- enlever les `const` qui empêchent tr(...) de compiler ----------
CONST_ERRORS = {
    'const_with_non_constant_argument',
    'invalid_constant',
    'non_constant_list_element',
    'non_constant_map_value',
    'non_constant_map_key',
    'non_constant_set_element',
    'const_initialized_with_non_constant_value',
    'const_constructor_param_type_mismatch',
    'const_eval_method_invocation',
    'const_tree_shaker',
    'non_constant_record_field',
    'invalid_constant_pattern_expression',
    'const_constructor_with_non_const_super',
}


def const_spans(src):
    spans = []
    lits = [(s, e) for s, e, _, _ in scan_literals(src)]

    def in_lit(p):
        return any(s <= p < e for s, e in lits)

    for m in re.finditer(r'\bconst\b', src):
        if in_lit(m.start()):
            continue
        j = m.end()
        # trouver la première parenthèse/crochet/accolade ouvrante de l'expression
        k = j
        while k < len(src) and src[k] not in '([{;,\n':
            k += 1
        while k < len(src) and src[k] == '\n':
            k += 1
        if k >= len(src) or src[k] not in '([{':
            # const Foo<…>(…) sur plusieurs lignes
            k2 = re.search(r'[(\[{;]', src[j:])
            if not k2 or src[j + k2.start()] == ';':
                continue
            k = j + k2.start()
        opener = src[k]
        closer = {'(': ')', '[': ']', '{': '}'}[opener]
        depth, p = 0, k
        while p < len(src):
            ch = src[p]
            if ch in '\'"':
                q = ch
                p += 1
                while p < len(src) and src[p] != q:
                    p += 2 if src[p] == '\\' else 1
            elif ch in '([{':
                depth += 1
            elif ch in ')]}':
                depth -= 1
                if depth == 0:
                    break
            p += 1
        spans.append((m.start(), m.end(), k, p))
    return spans


def fix_consts(paths, rounds=8):
    for _ in range(rounds):
        out = subprocess.run(
            ['/opt/flutter/bin/dart', 'analyze', '--format=machine', *paths], capture_output=True, text=True
        )
        out = out.stdout + out.stderr
        errs = {}
        for line in out.splitlines():
            f = line.split('|')
            if len(f) < 8 or f[0] != 'ERROR':
                continue
            code = f[2].lower()
            if code not in CONST_ERRORS:
                continue
            errs.setdefault(f[3], []).append((int(f[4]), int(f[5])))
        if not errs:
            return True
        for path, offsets in errs.items():
            src = open(path, encoding='utf-8').read()
            starts = [0] + [m.end() for m in re.finditer('\n', src)]
            offsets = [starts[ln - 1] + col - 1 for ln, col in offsets]
            remove = set()
            for off in offsets:
                for cs, ce, k, p in const_spans(src):
                    if k <= off <= p or cs <= off <= ce:
                        remove.add((cs, ce))
                # const de déclaration (const x = ...;) → final
                ls = src.rfind('\n', 0, off) + 1
                m = re.match(r'(\s*)const(\s)', src[ls:])
                if m and not remove:
                    remove.add((ls + len(m.group(1)), ls + len(m.group(1)) + 5))
            for cs, ce in sorted(remove, reverse=True):
                rest = src[ce:]
                stripped = rest.lstrip(' ')
                # « static const » / « const x = » → final ; sinon on retire le mot
                prev = src[max(0, cs - 20) : cs]
                if re.search(r'(^|\n)\s*(static\s+)?$', prev) and re.match(r'\s*([\w<>?, ]+\s+)?\w+\s*=', rest):
                    src = src[:cs] + 'final' + src[ce:]
                else:
                    src = src[:cs] + stripped if False else src[:cs] + rest.lstrip(' ')
            open(path, 'w', encoding='utf-8').write(src)
    return False


if __name__ == '__main__':
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    dry = '--dry' in sys.argv
    keys = set()
    total, skipped_all = 0, []
    for p in args:
        edits, skipped = wrap_file(p, dry=dry, keys=keys)
        total += len(edits)
        skipped_all += skipped
        print(f'{p}: {len(edits)} textes')
    if not dry and args:
        ok = fix_consts(args)
        print('const corrigés' if ok else 'ATTENTION : erreurs const restantes')
    if '--keys' in sys.argv:
        old = set()
        try:
            old = set(json.load(open('/tmp/i18n_keys.json')))
        except Exception:
            pass
        json.dump(sorted(old | keys), open('/tmp/i18n_keys.json', 'w'), ensure_ascii=False, indent=0)
    for s in skipped_all[:40]:
        print('  laissé (', s[3], ')', s[0], s[1], s[2][:70])
    print('total', total)
