import { HttpStatus, Inject, Injectable, Logger } from '@nestjs/common';
import { JwtService } from '@nestjs/jwt';
import { and, desc, eq, gt, isNull, sql } from 'drizzle-orm';
import { env } from '../../shared/config/env';
import { DbService, Tx } from '../../shared/db/db.service';
import { businesses, memberships, otpCodes, refreshTokens, users } from '../../shared/db/schema';
import { AppError } from '../../shared/http/app-error';
import { newId } from '../../shared/ids';
import { normalizePhone } from '../../shared/phone';
import { generateOtp, generateRefreshToken, hmac, safeEqualHex } from './crypto';
import { OTP_SENDER, OtpChannel, OtpSender } from './otp-sender';
import { NotificationsService } from '../notifications/notifications.service';
import { DemoService, DEMO_OWNER } from '../demo/demo.service';
import { Lang, dateTimeOf, msg } from '../../shared/i18n/i18n';

/** Renvoyer un code par le même moyen : 3 minutes (le code reste valable 5 minutes). */
const RESEND_DELAY_MS = 180_000;
/** Changer de moyen (WhatsApp → SMS…) : possible plus vite qu'un simple renvoi. */
const SWITCH_DELAY_MS = 60_000;

const CHANNEL_LABEL: Record<OtpChannel, string> = {
  sms: 'Le SMS',
  whatsapp: 'Le message WhatsApp',
  call: 'L’appel',
};

export interface TokenPair {
  accessToken: string;
  refreshToken: string;
  expiresIn: string;
}

/** Fraude : au-delà de tant de codes en une heure vers un même début de numéro, presque jamais utilisés. */
const FRAUD_WINDOW_CODES = 15;
const FRAUD_MAX_USED = 0.15;

const OTP_BLOCKED = () =>
  new AppError('OTP_BLOCKED', 'Les codes vers ce numéro sont suspendus pour le moment. Écrivez au support XIM.', 429);

@Injectable()
export class AuthService {
  private readonly logger = new Logger('Auth');

  constructor(
    private readonly dbs: DbService,
    private readonly jwt: JwtService,
    @Inject(OTP_SENDER) private readonly sender: OtpSender,
    private readonly notifications: NotificationsService,
    private readonly demo: DemoService,
  ) {}

  requirePhone(raw: string): string {
    const phone = normalizePhone(raw);
    if (!phone) throw new AppError('PHONE_INVALID', 'Numéro de téléphone invalide', HttpStatus.UNPROCESSABLE_ENTITY);
    return phone;
  }

  /** Moyens de recevoir le code proposés à l'écran de connexion, le premier par défaut. */
  otpChannels(): { channels: OtpChannel[]; default: OtpChannel } {
    const channels = [...this.sender.channels];
    return { channels, default: channels[0] };
  }

  /**
   * Envoie un code à 6 chiffres par le moyen choisi (WhatsApp, SMS, appel).
   * Un renvoi par minute ; changer de moyen est possible après 15 secondes.
   */
  async requestOtp(
    rawPhone: string,
    wanted?: OtpChannel,
    lang: Lang = 'fr',
  ): Promise<{ phone: string; expiresIn: number; channel: OtpChannel }> {
    const phone = this.requirePhone(rawPhone);
    const e = env();
    const db = this.dbs.db;
    const channel = wanted && this.sender.channels.includes(wanted) ? wanted : this.sender.channels[0];

    const [last] = await db
      .select({ createdAt: otpCodes.createdAt, channel: otpCodes.channel })
      .from(otpCodes)
      .where(eq(otpCodes.phone, phone))
      .orderBy(desc(otpCodes.createdAt))
      .limit(1);
    const wait = last && last.channel !== channel ? SWITCH_DELAY_MS : RESEND_DELAY_MS;
    if (last && Date.now() - last.createdAt.getTime() < wait) {
      throw new AppError(
        'OTP_TOO_SOON',
        wait === RESEND_DELAY_MS
          ? 'Patientez 3 minutes avant de redemander un code'
          : 'Patientez une minute avant de changer de moyen',
        429,
      );
    }

    // Compte de démonstration (validation des magasins d'applications) : code fixe, pas de SMS
    const review = this.isReview(phone);
    if (!review) {
      // Plafond sur 24 h par numéro : limite les devinettes (5 essais par code) et les envois de SMS payants
      const [{ n }] = (
        await db.execute(sql`
          SELECT count(*)::int AS n FROM core.otp_codes
          WHERE phone = ${phone} AND created_at > now() - interval '24 hours'`)
      ).rows as { n: number }[];
      if (n >= e.OTP_DAILY_LIMIT) {
        throw new AppError('OTP_DAILY_LIMIT', 'Trop de codes demandés pour ce numéro. Réessayez demain.', 429);
      }
      await this.guardFraud(db, phone);
    }
    const code = review ? e.REVIEW_CODE! : generateOtp();
    const otpId = newId();
    await db.insert(otpCodes).values({
      id: otpId,
      phone,
      codeHash: hmac(e.OTP_SECRET, `${phone}:${code}`),
      channel,
      expiresAt: new Date(Date.now() + e.OTP_TTL_SECONDS * 1000),
    });
    try {
      if (!review) await this.sender.send(phone, code, channel, lang);
    } catch (err) {
      // Le code n'est pas parti : on l'efface pour pouvoir redemander tout de suite.
      await db.delete(otpCodes).where(eq(otpCodes.id, otpId));
      this.logger.error(
        `Envoi du code (${channel}) impossible vers ${phone.slice(0, -4)}**** : ${(err as Error).message}`,
      );
      const what = CHANNEL_LABEL[channel];
      throw new AppError(
        'SMS_FAILED',
        msg('{0} n’a pas pu partir. Vérifiez le numéro, ou choisissez un autre moyen.', [msg(what)]),
        503,
      );
    }
    return { phone, expiresIn: e.OTP_TTL_SECONDS, channel };
  }

  /**
   * Fraude aux SMS (« SMS pumping ») : des robots demandent des codes vers des séries de numéros
   * pour toucher une part du prix de chaque SMS. Les comptes existants passent toujours ; les
   * nouveaux numéros d'un début de numéro bloqué (par l'équipe, ou automatiquement 24 h quand
   * beaucoup de codes partent sans jamais être utilisés) sont refusés.
   */
  private async guardFraud(db: DbService['db'], phone: string) {
    const known = (await db.execute(sql`SELECT 1 FROM core.users WHERE phone = ${phone}`)).rows.length > 0;
    if (known) return;
    const blocked = await db.execute(sql`
      SELECT prefix FROM core.otp_blocks
      WHERE ${phone} LIKE prefix || '%' AND (expires_at IS NULL OR expires_at > now()) LIMIT 1`);
    if (blocked.rows.length) throw OTP_BLOCKED();
    const prefix = phone.slice(0, 8);
    const [w] = (
      await db.execute(sql`
        SELECT count(*)::int AS sent, count(consumed_at)::int AS used, count(DISTINCT phone)::int AS numbers
        FROM core.otp_codes WHERE left(phone, 8) = ${prefix} AND created_at > now() - interval '1 hour'`)
    ).rows as { sent: number; used: number; numbers: number }[];
    if (w.sent >= FRAUD_WINDOW_CODES && w.numbers >= 8 && w.used / w.sent < FRAUD_MAX_USED) {
      await db.execute(sql`
        INSERT INTO core.otp_blocks (prefix, reason, auto, expires_at)
        VALUES (${prefix}, ${`Automatique : ${w.sent} codes en 1 h vers ${w.numbers} numéros, ${w.used} utilisés`}, true,
                now() + interval '24 hours')
        ON CONFLICT (prefix) DO NOTHING`);
      this.logger.warn(`Fraude SMS probable : ${prefix}… bloqué 24 h (${w.sent} codes, ${w.used} utilisés)`);
      throw OTP_BLOCKED();
    }
  }

  /** Vérifie le code ; crée le compte au premier passage ; active les invitations en attente. */
  async verifyOtp(rawPhone: string, code: string, deviceId?: string) {
    const phone = this.requirePhone(rawPhone);
    const e = env();

    const result = await this.dbs.transaction(async (tx) => {
      const check = await this.consumeCode(tx, phone, code);
      if (!check.ok) return check;

      let [user] = await tx.select().from(users).where(eq(users.phone, phone)).limit(1);
      const existing = !!user && user.status === 'active';
      if (!user) {
        [user] = await tx.insert(users).values({ id: newId(), phone }).returning();
      } else if (user.status === 'invited') {
        [user] = await tx
          .update(users)
          .set({ status: 'active', updatedAt: new Date() })
          .where(eq(users.id, user.id))
          .returning();
      } else if (user.status === 'suspended') {
        throw AppError.forbidden('Compte suspendu');
      }
      // Compte supprimé il y a moins de 30 jours : se reconnecter annule la suppression
      let restored = false;
      if (user.deletedAt) {
        const now = new Date();
        [user] = await tx
          .update(users)
          .set({ deletedAt: null, updatedAt: now })
          .where(eq(users.id, user.id))
          .returning();
        await tx
          .update(businesses)
          .set({ deletedAt: null, deletedBy: null, deletedWithAccount: false, updatedAt: now })
          .where(and(eq(businesses.ownerId, user.id), eq(businesses.deletedWithAccount, true)));
        restored = true;
        this.logger.log(`Compte ${user.id} restauré à la reconnexion`);
      }

      const joined = await tx
        .update(memberships)
        .set({ status: 'active' })
        .where(and(eq(memberships.userId, user.id), eq(memberships.status, 'invited')))
        .returning({ businessId: memberships.businessId });

      const newDevice = existing && deviceId ? await this.isNewDevice(tx, user.id, deviceId) : false;
      const tokens = await this.issueTokens(tx, user.id, deviceId);
      return {
        ok: true as const,
        newDevice: newDevice ? { userId: user.id, deviceId: deviceId! } : null,
        joined: {
          userId: user.id,
          phone: user.phone,
          name: user.fullName,
          businessIds: joined.map((j) => j.businessId),
        },
        session: {
          ...tokens,
          isNewUser: !user.fullName,
          ...(restored ? { restored: true } : {}),
          user: { id: user.id, phone: user.phone, fullName: user.fullName },
        },
      };
    });

    if (!result.ok) {
      throw new AppError('OTP_INVALID', 'Code incorrect', 400, { remainingAttempts: result.remainingAttempts });
    }
    // Compte de démonstration : boutique remplie et ventes à jour, sans passer par la création du profil
    if (this.isReview(phone)) {
      try {
        await this.demo.ensure(result.session.user.id);
        result.session = {
          ...result.session,
          isNewUser: false,
          user: { ...result.session.user, fullName: result.session.user.fullName ?? DEMO_OWNER },
        };
      } catch (err) {
        this.logger.error(`Boutique de démonstration impossible : ${(err as Error).message}`);
      }
    }
    // Connexion sur un appareil jamais vu alors que le compte est ouvert ailleurs : prévenir les autres appareils
    if (result.newDevice) {
      await this.notifyNewDevice(result.newDevice.userId, result.newDevice.deviceId).catch((e) =>
        this.logger.warn(`Alerte nouvel appareil non envoyée : ${(e as Error).message}`),
      );
    }
    // Invitation acceptée : le patron sait que son vendeur est bien connecté
    for (const businessId of result.joined.businessIds) {
      await this.notifyJoined(businessId, result.joined).catch((e) =>
        this.logger.warn(`Alerte « a rejoint l’équipe » non envoyée : ${(e as Error).message}`),
      );
    }
    return result.session;
  }

  private notifyJoined(businessId: string, who: { userId: string; phone: string; name: string | null }) {
    const label = who.name?.trim() || displayPhone(who.phone);
    return this.dbs.withTenant(businessId, (tx) =>
      this.notifications.push(tx, businessId, {
        kind: 'member_joined',
        title: msg('{0} a rejoint votre équipe', [label]),
        body: 'L’invitation est acceptée : il ou elle peut maintenant vendre avec son propre accès.',
        link: '/team',
        audience: 'members:read',
        actorId: who.userId,
        dedupeKey: `member_joined:${who.userId}`,
      }),
    );
  }

  /**
   * Vérifie le dernier code envoyé à ce numéro et le consomme. Un mauvais code compte une tentative
   * (la transaction est validée, l'appelant lève l'erreur ensuite).
   */
  private isReview(phone: string) {
    const e = env();
    return !!e.REVIEW_PHONE && !!e.REVIEW_CODE && phone === e.REVIEW_PHONE;
  }

  private async consumeCode(tx: Tx, phone: string, code: string) {
    const e = env();
    const [otp] = await tx
      .select()
      .from(otpCodes)
      .where(and(eq(otpCodes.phone, phone), isNull(otpCodes.consumedAt)))
      .orderBy(desc(otpCodes.createdAt))
      .limit(1)
      .for('update');

    if (!otp || otp.expiresAt.getTime() < Date.now()) {
      throw new AppError('OTP_EXPIRED', 'Code expiré, demandez-en un nouveau', 400);
    }
    if (otp.attempts >= e.OTP_MAX_ATTEMPTS) {
      throw new AppError('OTP_TOO_MANY_ATTEMPTS', 'Trop de tentatives, demandez un nouveau code', 429);
    }
    // Code vérifié chez le fournisseur (Twilio Verify) ou comparé à celui tiré par le serveur
    const valid =
      this.sender.check && !this.isReview(phone)
        ? await this.sender.check(phone, code)
        : safeEqualHex(otp.codeHash, hmac(e.OTP_SECRET, `${phone}:${code}`));
    if (!valid) {
      await tx
        .update(otpCodes)
        .set({ attempts: otp.attempts + 1 })
        .where(eq(otpCodes.id, otp.id));
      return { ok: false as const, remainingAttempts: Math.max(0, e.OTP_MAX_ATTEMPTS - otp.attempts - 1) };
    }
    await tx.update(otpCodes).set({ consumedAt: new Date() }).where(eq(otpCodes.id, otp.id));
    return { ok: true as const };
  }

  /**
   * Page web « Supprimer mon compte » (exigée par Google Play) : le code reçu prouve que la personne
   * détient le numéro. Ne crée pas de compte et ne restaure pas un compte déjà supprimé.
   */
  async verifyForDeletion(rawPhone: string, code: string): Promise<string> {
    const phone = this.requirePhone(rawPhone);
    const result = await this.dbs.transaction(async (tx) => {
      const check = await this.consumeCode(tx, phone, code);
      if (!check.ok) return check;
      const [user] = await tx.select().from(users).where(eq(users.phone, phone)).limit(1);
      return { ok: true as const, userId: user && !user.deletedAt ? user.id : null };
    });
    if (!result.ok) {
      throw new AppError('OTP_INVALID', 'Code incorrect', 400, { remainingAttempts: result.remainingAttempts });
    }
    if (!result.userId) throw AppError.notFound('Compte XIM pour ce numéro');
    return result.userId;
  }

  /** Rotation : l'ancien jeton est révoqué. Réutiliser un jeton révoqué révoque toute la session. */
  async refresh(refreshToken: string): Promise<TokenPair> {
    const hash = hmac(env().JWT_REFRESH_SECRET, refreshToken);
    const result = await this.dbs.transaction(async (tx) => {
      const [row] = await tx
        .select()
        .from(refreshTokens)
        .where(eq(refreshTokens.tokenHash, hash))
        .limit(1)
        .for('update');
      if (!row || row.expiresAt.getTime() < Date.now()) return { ok: false as const };
      if (row.revokedAt) {
        // Jeton déjà utilisé : possible vol. On coupe toutes les sessions de l'utilisateur.
        await tx
          .update(refreshTokens)
          .set({ revokedAt: new Date() })
          .where(and(eq(refreshTokens.userId, row.userId), isNull(refreshTokens.revokedAt)));
        return { ok: false as const };
      }
      // Compte suspendu ou supprimé depuis la connexion : la session s'arrête là
      const [u] = await tx
        .select({ status: users.status, deletedAt: users.deletedAt })
        .from(users)
        .where(eq(users.id, row.userId))
        .limit(1);
      if (!u || u.status === 'suspended' || u.deletedAt) {
        await tx
          .update(refreshTokens)
          .set({ revokedAt: new Date() })
          .where(and(eq(refreshTokens.userId, row.userId), isNull(refreshTokens.revokedAt)));
        return { ok: false as const };
      }
      return { ok: true as const, pair: await this.issueTokens(tx, row.userId, row.deviceId ?? undefined, row.id) };
    });
    if (!result.ok) throw new AppError('TOKEN_INVALID', 'Session invalide ou expirée, reconnectez-vous', 401);
    return result.pair;
  }

  async logout(refreshToken: string): Promise<void> {
    const hash = hmac(env().JWT_REFRESH_SECRET, refreshToken);
    await this.dbs.db
      .update(refreshTokens)
      .set({ revokedAt: new Date() })
      .where(and(eq(refreshTokens.tokenHash, hash), isNull(refreshTokens.revokedAt)));
  }

  /** Déconnecte tous les appareils de l'utilisateur (sessions révoquées). Renvoie le nombre de sessions fermées. */
  async logoutAll(userId: string): Promise<number> {
    const rows = await this.dbs.db
      .update(refreshTokens)
      .set({ revokedAt: new Date() })
      .where(and(eq(refreshTokens.userId, userId), isNull(refreshTokens.revokedAt)))
      .returning({ id: refreshTokens.id });
    return rows.length;
  }

  /** Appareil jamais utilisé par ce compte, qui a déjà une session ouverte ailleurs ? */
  private async isNewDevice(tx: Tx, userId: string, deviceId: string): Promise<boolean> {
    const r = (
      await tx.execute(sql`
        SELECT
          EXISTS (SELECT 1 FROM core.refresh_tokens WHERE user_id = ${userId} AND device_id = ${deviceId}) AS known,
          EXISTS (SELECT 1 FROM core.refresh_tokens WHERE user_id = ${userId} AND revoked_at IS NULL
                    AND expires_at > now() AND device_id IS DISTINCT FROM ${deviceId}) AS elsewhere`)
    ).rows[0] as { known: boolean; elsewhere: boolean };
    return !r.known && r.elsewhere;
  }

  /** « Nouvelle connexion sur un iPhone » : notification au titulaire du compte, sur ses autres appareils. */
  private async notifyNewDevice(userId: string, deviceId: string, now = new Date()) {
    const [m] = await this.dbs.transaction((tx) =>
      tx
        .select({ businessId: memberships.businessId })
        .from(memberships)
        .innerJoin(businesses, eq(businesses.id, memberships.businessId))
        .where(and(eq(memberships.userId, userId), eq(memberships.status, 'active'), isNull(businesses.deletedAt)))
        .orderBy(memberships.createdAt)
        .limit(1),
    );
    if (!m) return;
    const device = deviceLabel(deviceId);
    const at = dateTimeOf(now);
    await this.dbs.withTenant(m.businessId, (tx) =>
      this.notifications.push(tx, m.businessId, {
        kind: 'new_device',
        title: msg('Nouvelle connexion sur {0}', [device]),
        body: msg('Le {0}. Si ce n’est pas vous : Profil → « Déconnecter tous les appareils ».', [at]),
        link: '/account',
        audience: 'sales:read',
        userId,
        dedupeKey: `new_device:${userId}:${deviceId}`,
      }),
    );
  }

  private async issueTokens(tx: Tx, userId: string, deviceId?: string, replacing?: string): Promise<TokenPair> {
    const e = env();
    const accessToken = await this.jwt.signAsync(
      { sub: userId, typ: 'access' },
      // JWT_ACCESS_TTL est une durée « ms » (ex. 15m), validée au démarrage
      { secret: e.JWT_ACCESS_SECRET, algorithm: 'HS256', expiresIn: e.JWT_ACCESS_TTL as unknown as number },
    );
    const refreshToken = generateRefreshToken();
    const id = newId();
    await tx.insert(refreshTokens).values({
      id,
      userId,
      tokenHash: hmac(e.JWT_REFRESH_SECRET, refreshToken),
      deviceId: deviceId ?? null,
      expiresAt: new Date(Date.now() + e.REFRESH_TTL_DAYS * 24 * 3600 * 1000),
    });
    if (replacing) {
      await tx
        .update(refreshTokens)
        .set({ revokedAt: new Date(), replacedBy: id })
        .where(and(eq(refreshTokens.id, replacing), gt(refreshTokens.expiresAt, new Date())));
    }
    return { accessToken, refreshToken, expiresIn: e.JWT_ACCESS_TTL };
  }
}

/** « un iPhone », « un téléphone Android », « un navigateur web » (préfixe de l'identifiant envoyé par l'app). */
export function deviceLabel(deviceId: string): string {
  const kind = deviceId.split(':')[0];
  return kind === 'ios'
    ? 'un iPhone'
    : kind === 'android'
      ? 'un téléphone Android'
      : kind === 'web'
        ? 'un navigateur web'
        : 'un nouvel appareil';
}

/** « +221 77 123 45 67 » pour un numéro E.164 (groupes de 2 après l'indicatif). */
function displayPhone(phone: string): string {
  const m = /^\+(\d{3})(\d+)$/.exec(phone);
  if (!m) return phone;
  const rest = m[2];
  // 9 chiffres (Sénégal, Congo) : 77 123 45 67 ; sinon par paires (Côte d'Ivoire : 07 07 12 34 56)
  const groups =
    rest.length === 9
      ? [rest.slice(0, 2), rest.slice(2, 5), ...(rest.slice(5).match(/\d{2}/g) ?? [])]
      : (rest.match(/\d{1,2}/g) ?? []);
  return [`+${m[1]}`, ...groups].join(' ');
}
