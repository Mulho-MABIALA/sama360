import * as Sentry from '@sentry/nestjs';

/** Numéros de téléphone masqués dans les messages envoyés à Sentry (+221 77 *** ** 67). */
export function maskPhones(text: string): string {
  return text.replace(/\+?\d[\d ]{7,}\d/g, (m) => {
    const digits = m.replace(/\D/g, '');
    return digits.length < 8 ? m : `${m.slice(0, 4)}…${digits.slice(-2)}`;
  });
}

/**
 * Suivi des plantages (Sentry). Inactif tant que SENTRY_DSN n'est pas défini.
 * Aucune donnée personnelle : ni corps de requête, ni jeton, ni numéro de téléphone en clair.
 */
export function initSentry(service: 'api' | 'worker') {
  const dsn = process.env.SENTRY_DSN;
  if (!dsn) return false;
  Sentry.init({
    dsn,
    environment: process.env.NODE_ENV ?? 'development',
    release: process.env.RENDER_GIT_COMMIT,
    serverName: service,
    tracesSampleRate: 0,
    beforeSend(event) {
      if (event.request) {
        delete event.request.data;
        delete event.request.cookies;
        const h = event.request.headers ?? {};
        for (const k of Object.keys(h)) {
          if (/authorization|cookie|idempotency-key/i.test(k)) delete h[k];
        }
      }
      if (event.message) event.message = maskPhones(event.message);
      for (const ex of event.exception?.values ?? []) {
        if (ex.value) ex.value = maskPhones(ex.value);
      }
      return event;
    },
  });
  return true;
}

/** Erreur inattendue (500) : envoyée à Sentry avec l'utilisateur et la boutique concernés (identifiants seulement). */
export function reportError(exception: unknown, ctx: { userId?: string; businessId?: string; route?: string }) {
  if (!process.env.SENTRY_DSN) return;
  Sentry.withScope((scope) => {
    if (ctx.userId) scope.setUser({ id: ctx.userId });
    if (ctx.businessId) scope.setTag('business_id', ctx.businessId);
    if (ctx.route) scope.setTag('route', ctx.route);
    Sentry.captureException(exception);
  });
}
