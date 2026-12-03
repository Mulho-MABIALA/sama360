/** Outils de période pour les rapports (Dakar = UTC+0 : les jours sont des jours UTC). */

export const DAY_MS = 86_400_000;
export const MAX_REPORT_DAYS = 400;

export const dayStart = (d: string) => new Date(`${d}T00:00:00Z`);
export const toDay = (d: Date) => d.toISOString().slice(0, 10);

/** Fuseau du pays de la boutique : Sénégal et Côte d'Ivoire à UTC, Congo à UTC+1. */
export const TIME_ZONE: Record<string, string> = { SN: 'Africa/Dakar', CI: 'Africa/Abidjan', CG: 'Africa/Brazzaville' };
const OFFSET_MIN: Record<string, number> = { SN: 0, CI: 0, CG: 60 };
export const timeZoneOf = (country: string) => TIME_ZONE[country] ?? 'Africa/Dakar';

/** Minuit (heure de la boutique) du jour [d], en instant UTC. */
export const localStart = (d: string, country: string) =>
  new Date(dayStart(d).getTime() - (OFFSET_MIN[country] ?? 0) * 60_000);
/** Minuit à la fin du jour [d] (heure de la boutique). */
export const localEnd = (d: string, country: string) => new Date(localStart(d, country).getTime() + DAY_MS);
/** Aujourd'hui, à l'heure de la boutique (AAAA-MM-JJ). */
export const localToday = (country: string, now = new Date()) =>
  toDay(new Date(now.getTime() + (OFFSET_MIN[country] ?? 0) * 60_000));

/** Nombre de jours de la période, bornes comprises. */
export function spanDays(from: string, to: string): number {
  return Math.round((dayStart(to).getTime() - dayStart(from).getTime()) / DAY_MS) + 1;
}

/** Période précédente de même durée, juste avant [from, to]. */
export function previousPeriod(from: string, to: string): { from: string; to: string } {
  const n = spanDays(from, to);
  const prevTo = new Date(dayStart(from).getTime() - DAY_MS);
  const prevFrom = new Date(prevTo.getTime() - (n - 1) * DAY_MS);
  return { from: toDay(prevFrom), to: toDay(prevTo) };
}

/** Graphique : un point par jour jusqu'à 62 jours, sinon un point par mois. */
export function granularity(from: string, to: string): 'day' | 'month' {
  return spanDays(from, to) <= 62 ? 'day' : 'month';
}

/** Toutes les étiquettes de la série (jours ou mois sans vente compris), pour un graphique continu. */
export function bucketsOf(from: string, to: string, g: 'day' | 'month'): string[] {
  const out: string[] = [];
  if (g === 'day') {
    for (let t = dayStart(from).getTime(); t <= dayStart(to).getTime(); t += DAY_MS) out.push(toDay(new Date(t)));
    return out;
  }
  const end = to.slice(0, 7);
  let [y, m] = from.slice(0, 7).split('-').map(Number);
  for (;;) {
    const key = `${y}-${String(m).padStart(2, '0')}`;
    out.push(key);
    if (key >= end) break;
    m++;
    if (m > 12) {
      m = 1;
      y++;
    }
  }
  return out;
}

/** Évolution en % (null si la période précédente est à zéro). */
export function changePct(current: number, previous: number): number | null {
  if (previous === 0) return null;
  return Math.round(((current - previous) / previous) * 1000) / 10;
}
