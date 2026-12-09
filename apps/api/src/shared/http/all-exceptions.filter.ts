import { ArgumentsHost, Catch, ExceptionFilter, HttpException, HttpStatus, Logger } from '@nestjs/common';
import { ThrottlerException } from '@nestjs/throttler';
import type { Request, Response } from 'express';
import { reportError } from '../observability/sentry';
import type { AppRequest } from '../auth/auth.types';
import { AppError } from './app-error';
import { langOf, t } from '../i18n/i18n';

/** Toutes les erreurs sortent au format { error: { code, message, details? } }. */
@Catch()
export class AllExceptionsFilter implements ExceptionFilter {
  private readonly logger = new Logger('HTTP');

  catch(exception: unknown, host: ArgumentsHost): void {
    const res = host.switchToHttp().getResponse<Response>();
    // Messages dans la langue de l'app (en-tête X-Lang) ou du navigateur
    const lang = langOf(host.switchToHttp().getRequest<Request>()?.headers);

    if (exception instanceof AppError) {
      res.status(exception.status).json({
        error: {
          code: exception.code,
          message: t(exception.msg, lang),
          details: translateDetails(exception.details, lang),
        },
      });
      return;
    }

    if (exception instanceof ThrottlerException) {
      res.status(HttpStatus.TOO_MANY_REQUESTS).json({
        error: { code: 'RATE_LIMITED', message: t('Trop de requêtes, réessayez dans un instant', lang) },
      });
      return;
    }

    if (exception instanceof HttpException) {
      const status = exception.getStatus();
      const code =
        (
          {
            401: 'UNAUTHENTICATED',
            403: 'FORBIDDEN',
            404: 'NOT_FOUND',
            413: 'PAYLOAD_TOO_LARGE',
            429: 'RATE_LIMITED',
          } as const
        )[status as 401] ?? (status < 500 ? 'VALIDATION_FAILED' : 'INTERNAL');
      res.status(status).json({ error: { code, message: exception.message } });
      return;
    }

    // Violation d'unicité PostgreSQL
    // (drizzle ≥ 0.44 enveloppe l'erreur PostgreSQL dans `cause`)
    const pg = (exception as { code?: string; cause?: { code?: string } } | null) ?? null;
    if (pg && typeof pg === 'object' && (pg.code === '23505' || pg.cause?.code === '23505')) {
      res
        .status(HttpStatus.CONFLICT)
        .json({ error: { code: 'CONFLICT', message: t('Cette valeur existe déjà', lang) } });
      return;
    }

    this.logger.error(exception instanceof Error ? exception.stack : String(exception));
    const req = host.switchToHttp().getRequest<Request>() as AppRequest | undefined;
    reportError(exception, {
      userId: req?.user?.id,
      businessId: req?.tenant?.businessId,
      route: req ? `${req.method} ${req.route?.path ?? req.path}` : undefined,
    });
    res.status(HttpStatus.INTERNAL_SERVER_ERROR).json({
      error: { code: 'INTERNAL', message: t('Erreur interne', lang) },
    });
  }
}

/** Détails de validation : { field, message } → message traduit. */
function translateDetails(details: unknown, lang: ReturnType<typeof langOf>): unknown {
  if (lang === 'fr' || !Array.isArray(details)) return details;
  return details.map((d) =>
    d && typeof d === 'object' && typeof (d as { message?: unknown }).message === 'string'
      ? { ...d, message: t((d as { message: string }).message, lang) }
      : d,
  );
}
