import { CanActivate, ExecutionContext, Injectable } from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import { JwtService } from '@nestjs/jwt';
import { env } from '../config/env';
import { AppError } from '../http/app-error';
import type { AccessTokenPayload, AppRequest } from './auth.types';
import { IS_PUBLIC } from './decorators';

/** Garde globale : toute route exige un jeton d'accès valide, sauf @Public(). */
@Injectable()
export class JwtAuthGuard implements CanActivate {
  constructor(
    private readonly reflector: Reflector,
    private readonly jwt: JwtService,
  ) {}

  async canActivate(ctx: ExecutionContext): Promise<boolean> {
    const isPublic = this.reflector.getAllAndOverride<boolean>(IS_PUBLIC, [ctx.getHandler(), ctx.getClass()]);
    if (isPublic) return true;

    const req = ctx.switchToHttp().getRequest<AppRequest>();
    const header = req.headers.authorization ?? '';
    const [scheme, token] = header.split(' ');
    if (scheme !== 'Bearer' || !token) {
      throw new AppError('UNAUTHENTICATED', 'Authentification requise', 401);
    }
    try {
      const payload = await this.jwt.verifyAsync<AccessTokenPayload>(token, {
        secret: env().JWT_ACCESS_SECRET,
        algorithms: ['HS256'],
      });
      if (payload.typ !== 'access') throw new Error('mauvais type de jeton');
      req.user = payload.sv ? { id: payload.sub, support: payload.sv } : { id: payload.sub };
    } catch {
      throw new AppError('TOKEN_INVALID', 'Jeton invalide ou expiré', 401);
    }
    // Vue support : on regarde, on ne touche à rien (et seulement la boutique autorisée)
    if (req.user.support) {
      if (!['GET', 'HEAD'].includes(req.method)) {
        throw new AppError('SUPPORT_READ_ONLY', 'Vue support XIM : lecture seule, aucune modification possible', 403);
      }
      const asked = req.header('x-business-id');
      if (asked && asked !== req.user.support) {
        throw new AppError('NOT_A_MEMBER', "Vous n'avez pas accès à cette entreprise", 403);
      }
    }
    return true;
  }
}
