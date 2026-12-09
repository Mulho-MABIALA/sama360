import { EN } from './en';

/** Langues de l'API. Le texte français sert de clé ; l'anglais vient de [EN]. */
export const LANGS = ['fr', 'en'] as const;
export type Lang = (typeof LANGS)[number];

/** Montant en francs, mis en forme selon la langue au moment de l'affichage. */
export interface Money {
  readonly money: number;
}

/** Texte à traduire plus tard (au moment de l'affichage, selon le lecteur) : clé française + valeurs. */
export interface Msg {
  readonly fr: string;
  readonly args?: readonly Arg[];
}
/** Valeur insérée : texte, nombre, montant ([money]) ou autre texte à traduire ([msg]). */
export type Arg = unknown;

export const msg = (fr: string, args: readonly Arg[] = []): Msg => ({ fr, args });
export const money = (n: number): Money => ({ money: Math.round(n) });
/** Nom du mois (« novembre » / « November »). */
export const monthOf = (d: Date) => ({ month: d.toISOString() });
/** Liste de textes à traduire, séparés par des virgules. */
/** Date et heure de Dakar (« 9 décembre à 16:45 » / « 9 December at 16:45 »). */
export const dateTimeOf = (d: Date) => ({ datetime: d.toISOString() });
export const listOf = (items: readonly (string | Msg)[], sep = ', ') => ({ list: items, sep });

export const isMsg = (x: unknown): x is Msg => typeof x === 'object' && x !== null && typeof (x as Msg).fr === 'string';
const isMoney = (x: unknown): x is Money => typeof x === 'object' && x !== null && 'money' in x;

/** « 12 500 F » / « 12,500 F ». */
export function formatMoney(n: number, lang: Lang): string {
  const s = Math.abs(n)
    .toString()
    .replace(/\B(?=(\d{3})+(?!\d))/g, lang === 'en' ? ',' : ' ');
  return `${n < 0 ? '−' : ''}${s} F`;
}

/** Texte final dans la langue voulue ; une phrase sans traduction reste en français. */
export function t(text: string | Msg, lang: Lang = 'fr'): string {
  const m: Msg = typeof text === 'string' ? { fr: text } : text;
  let s = lang === 'fr' ? m.fr : (EN[m.fr] ?? m.fr);
  (m.args ?? []).forEach((a, i) => {
    const v =
      a == null
        ? ''
        : isMoney(a)
          ? formatMoney(a.money, lang)
          : isMsg(a)
            ? t(a, lang)
            : typeof a === 'object' && 'month' in a
              ? new Intl.DateTimeFormat(lang === 'en' ? 'en-GB' : 'fr-FR', { month: 'long', timeZone: 'UTC' }).format(
                  new Date((a as { month: string }).month),
                )
              : typeof a === 'object' && 'datetime' in a
                ? new Intl.DateTimeFormat(lang === 'en' ? 'en-GB' : 'fr-FR', {
                    timeZone: 'Africa/Dakar',
                    day: 'numeric',
                    month: 'long',
                    hour: '2-digit',
                    minute: '2-digit',
                  }).format(new Date((a as { datetime: string }).datetime))
                : typeof a === 'object' && 'list' in a
                  ? (a as { list: (string | Msg)[]; sep?: string }).list
                      .map((x) => t(x, lang))
                      .join((a as { sep?: string }).sep ?? ', ')
                  : String(a);
    s = s.split(`{${i}}`).join(v);
  });
  return s;
}

/** Singulier ou pluriel : `plural(n, '{0} vente', '{0} ventes')`. */
export const plural = (n: number, one: string, many: string, more: readonly Arg[] = []): Msg =>
  msg(Math.abs(n) < 2 ? one : many, [n, ...more]);

/** Langue d'une requête : en-tête X-Lang (app), sinon Accept-Language (navigateur). */
export function langOf(headers: Record<string, string | string[] | undefined> | undefined): Lang {
  const pick = (v: string | string[] | undefined) => (Array.isArray(v) ? v[0] : v)?.trim().toLowerCase() ?? '';
  const x = pick(headers?.['x-lang']);
  if (x === 'en' || x === 'fr') return x;
  const accept = pick(headers?.['accept-language']);
  // « en-US,en;q=0.9,fr;q=0.8 » : la première langue connue l'emporte
  for (const part of accept.split(',')) {
    const code = part.split(';')[0].trim().slice(0, 2);
    if (code === 'fr' || code === 'en') return code;
  }
  return 'fr';
}

export const asLang = (v: unknown): Lang => (v === 'en' ? 'en' : 'fr');

/** Pages publiques : ?lang=en|fr dans le lien, sinon la langue du navigateur du client. */
export function pageLang(req: {
  query?: Record<string, unknown>;
  headers: Record<string, string | string[] | undefined>;
}): Lang {
  const q = req.query?.lang;
  return q === 'en' || q === 'fr' ? q : langOf(req.headers);
}
