import { CallHandler, ExecutionContext, Injectable, NestInterceptor } from '@nestjs/common';
import type { Request } from 'express';
import { map, Observable } from 'rxjs';
import { EN } from './en';
import { langOf } from './i18n';

/**
 * Libellés renvoyés par l'API (statut d'une commande, moyen de paiement, rôle, étapes de la boutique…) :
 * traduits pour une app ou un navigateur en anglais. Seulement des clés connues, et seulement si la
 * phrase exacte est dans le dictionnaire : les noms saisis par les commerçants ne sont jamais touchés.
 */
const KEYS = new Set(['label', 'hint', 'statusLabel', 'payLabel', 'roleName', 'methodLabel', 'description_label']);

function translate(v: unknown, depth = 0): unknown {
  if (depth > 8 || v === null || typeof v !== 'object') return v;
  if (Array.isArray(v)) return v.map((x) => translate(x, depth + 1));
  if (v instanceof Date || Buffer.isBuffer(v)) return v;
  const out: Record<string, unknown> = {};
  for (const [k, x] of Object.entries(v as Record<string, unknown>)) {
    out[k] = typeof x === 'string' && KEYS.has(k) ? (EN[x] ?? x) : translate(x, depth + 1);
  }
  return out;
}

@Injectable()
export class TranslateResponseInterceptor implements NestInterceptor {
  intercept(ctx: ExecutionContext, next: CallHandler): Observable<unknown> {
    if (ctx.getType() !== 'http') return next.handle();
    const lang = langOf(ctx.switchToHttp().getRequest<Request>().headers);
    if (lang === 'fr') return next.handle();
    return next.handle().pipe(map((body) => (typeof body === 'string' ? body : translate(body))));
  }
}
