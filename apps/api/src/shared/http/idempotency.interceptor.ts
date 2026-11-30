import { CallHandler, ExecutionContext, HttpStatus, Injectable, NestInterceptor, StreamableFile } from '@nestjs/common';
import { HTTP_CODE_METADATA } from '@nestjs/common/constants';
import { sql } from 'drizzle-orm';
import type { Request, Response } from 'express';
import { catchError, from, Observable, of, switchMap, throwError } from 'rxjs';

import { DbService } from '../db/db.service';
import { AppError } from './app-error';

const WRITES = new Set(['POST', 'PUT', 'PATCH', 'DELETE']);
/** Une requête restée « en cours » plus longtemps (serveur arrêté au milieu) peut être rejouée. */
const STALE_MS = 2 * 60_000;
/** Durée de conservation des réponses. */
const KEEP = '7 days';

type Row = { status: number | null; body: unknown; method: string; path: string; created_at: Date | string };

/**
 * Idempotence : une requête d'écriture avec l'en-tête « Idempotency-Key » n'est exécutée qu'une fois
 * par utilisateur. Un renvoi (réponse perdue, double appui) reçoit la même réponse, sans refaire
 * la vente, le remboursement ou la dépense. Une erreur n'est pas gardée : on peut réessayer.
 */
@Injectable()
export class IdempotencyInterceptor implements NestInterceptor {
  constructor(private readonly dbs: DbService) {}

  intercept(ctx: ExecutionContext, next: CallHandler): Observable<unknown> {
    const req = ctx.switchToHttp().getRequest<Request & { user?: { id: string } }>();
    const res = ctx.switchToHttp().getResponse<Response>();
    const raw = req.headers['idempotency-key'];
    const key = typeof raw === 'string' ? raw.trim() : '';
    const userId = req.user?.id;
    if (!key || !userId || !WRITES.has(req.method)) return next.handle();
    if (key.length > 100) throw new AppError('VALIDATION_FAILED', 'Idempotency-Key trop longue', 422);
    const path = req.originalUrl.split('?')[0];

    return from(this.claim(userId, key, req.method, path)).pipe(
      switchMap((saved) => {
        if (saved) {
          res.status(saved.status);
          res.setHeader('Idempotent-Replayed', 'true');
          return of(saved.body);
        }
        return next.handle().pipe(
          switchMap((body) =>
            // Fichier en retour (PDF…) : rien à garder, on libère la clé
            from(
              body instanceof StreamableFile || Buffer.isBuffer(body)
                ? this.release(userId, key)
                : this.store(userId, key, this.statusOf(ctx, req.method), body),
            ).pipe(switchMap(() => of(body))),
          ),
          // Échec : rien n'a été enregistré (transaction annulée), on libère la clé pour réessayer
          catchError((err: unknown) => from(this.release(userId, key)).pipe(switchMap(() => throwError(() => err)))),
        );
      }),
    );
  }

  /** Code HTTP de la réponse : celui de @HttpCode, sinon 201 pour POST et 200 pour le reste (règle de Nest). */
  private statusOf(ctx: ExecutionContext, method: string): number {
    const code = Reflect.getMetadata(HTTP_CODE_METADATA, ctx.getHandler()) as number | undefined;
    return code ?? (method === 'POST' ? HttpStatus.CREATED : HttpStatus.OK);
  }

  /** Réserve la clé ; si elle a déjà servi, renvoie la réponse gardée. */
  private async claim(
    userId: string,
    key: string,
    method: string,
    path: string,
  ): Promise<{ status: number; body: unknown } | null> {
    // De temps en temps : on oublie les vieilles clés
    if (Math.random() < 0.01) {
      await this.dbs.db.execute(sql`DELETE FROM core.idempotency_keys WHERE created_at < now() - ${KEEP}::interval`);
    }
    const inserted = await this.dbs.db.execute(sql`
      INSERT INTO core.idempotency_keys (user_id, key, method, path)
      VALUES (${userId}, ${key}, ${method}, ${path})
      ON CONFLICT DO NOTHING RETURNING key`);
    if (inserted.rows.length) return null;
    const [row] = (
      await this.dbs.db.execute(sql`
        SELECT status, body, method, path, created_at FROM core.idempotency_keys
        WHERE user_id = ${userId} AND key = ${key}`)
    ).rows as Row[];
    if (!row) return this.claim(userId, key, method, path); // libérée entre-temps
    if (row.method !== method || row.path !== path) {
      throw new AppError('CONFLICT', 'Cette clé d’idempotence a déjà servi pour une autre opération', 409);
    }
    if (row.status != null) return { status: row.status, body: row.body ?? null };
    if (Date.now() - new Date(row.created_at).getTime() > STALE_MS) {
      await this.release(userId, key);
      return this.claim(userId, key, method, path);
    }
    throw new AppError('CONFLICT', 'Opération déjà en cours, réessayez dans un instant', 409);
  }

  private async store(userId: string, key: string, status: number, body: unknown) {
    await this.dbs.db.execute(sql`
      UPDATE core.idempotency_keys SET status = ${status}, body = ${JSON.stringify(body ?? null)}::jsonb
      WHERE user_id = ${userId} AND key = ${key}`);
  }

  private async release(userId: string, key: string) {
    await this.dbs.db.execute(
      sql`DELETE FROM core.idempotency_keys WHERE user_id = ${userId} AND key = ${key} AND status IS NULL`,
    );
  }
}
