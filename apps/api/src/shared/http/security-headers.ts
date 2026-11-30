import type { NextFunction, Request, Response } from 'express';

/**
 * En-têtes de sécurité de base (équivalent minimal de helmet) :
 * pas de devinette de type, pas d'affichage dans un cadre d'un autre site, référent discret,
 * HTTPS imposé en production. Les pages servies (boutique, CGU, app web) restent utilisables.
 */
export function securityHeaders(production: boolean) {
  return (_req: Request, res: Response, next: NextFunction) => {
    res.setHeader('X-Content-Type-Options', 'nosniff');
    res.setHeader('X-Frame-Options', 'SAMEORIGIN');
    res.setHeader('Referrer-Policy', 'strict-origin-when-cross-origin');
    res.setHeader('Permissions-Policy', 'camera=(self), microphone=(), geolocation=()');
    if (production) res.setHeader('Strict-Transport-Security', 'max-age=31536000; includeSubDomains');
    next();
  };
}
