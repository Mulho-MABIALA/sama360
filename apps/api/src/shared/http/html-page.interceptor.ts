import { CallHandler, ExecutionContext, Injectable, NestInterceptor } from '@nestjs/common';
import type { Response } from 'express';
import { randomBytes } from 'node:crypto';
import { map, Observable } from 'rxjs';

/**
 * Pages HTML servies par l'API (boutique, réservation, CGU…) : politique de contenu stricte.
 * Seuls les scripts de la page elle-même s'exécutent (jeton « nonce » tiré à chaque affichage) :
 * un texte piégé (nom de produit, description…) ne pourra jamais lancer de script.
 */
@Injectable()
export class HtmlPageInterceptor implements NestInterceptor {
  intercept(ctx: ExecutionContext, next: CallHandler): Observable<unknown> {
    const res = ctx.switchToHttp().getResponse<Response>();
    const nonce = randomBytes(16).toString('base64');
    res.setHeader('Content-Security-Policy', contentSecurityPolicy(nonce));
    res.setHeader('Cross-Origin-Opener-Policy', 'same-origin');
    res.setHeader('Cross-Origin-Resource-Policy', 'same-origin');
    return next.handle().pipe(map((html) => (typeof html === 'string' ? withNonce(html, nonce) : html)));
  }
}

export function contentSecurityPolicy(nonce: string) {
  return [
    "default-src 'self'",
    `script-src 'nonce-${nonce}'`,
    "style-src 'self' 'unsafe-inline'",
    "img-src 'self' data: blob:",
    "connect-src 'self'",
    "font-src 'self' data:",
    "object-src 'none'",
    "base-uri 'none'",
    "form-action 'self'",
    "frame-ancestors 'self'",
  ].join('; ');
}

export function withNonce(html: string, nonce: string) {
  return html.replace(/<script(?=[\s>])/g, `<script nonce="${nonce}"`);
}
