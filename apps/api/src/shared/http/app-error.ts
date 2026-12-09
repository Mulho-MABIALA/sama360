import { HttpStatus } from '@nestjs/common';
import { Msg, msg, t } from '../i18n/i18n';

/** Codes d'erreur stables, exposés aux clients (mobile, back-office). */
export type ErrorCode =
  | 'VALIDATION_FAILED'
  | 'VARIANT_REQUIRED'
  | 'UNAUTHENTICATED'
  | 'TOKEN_INVALID'
  | 'OTP_INVALID'
  | 'OTP_EXPIRED'
  | 'OTP_TOO_MANY_ATTEMPTS'
  | 'OTP_TOO_SOON'
  | 'OTP_DAILY_LIMIT'
  | 'SMS_FAILED'
  | 'PHONE_INVALID'
  | 'BUSINESS_REQUIRED'
  | 'NOT_A_MEMBER'
  | 'INSUFFICIENT_PERMISSION'
  | 'MODULE_NOT_ENABLED'
  | 'NOT_FOUND'
  | 'CONFLICT'
  | 'FORBIDDEN'
  | 'RATE_LIMITED'
  | 'PAYLOAD_TOO_LARGE'
  | 'CREDIT_REQUIRES_CUSTOMER'
  | 'CASH_CLOSED'
  | 'ASSISTANT_DISABLED'
  | 'SLOT_TAKEN'
  | 'PRO_REQUIRED'
  | 'ASSISTANT_LIMIT'
  | 'ASSISTANT_UNAVAILABLE'
  | 'SCAN_LIMIT'
  | 'SCAN_UNAVAILABLE'
  | 'LOCATION_NOT_EMPTY'
  | 'INSUFFICIENT_STOCK'
  | 'OVERPAYMENT'
  | 'REPAYMENT_EXCEEDS_BALANCE'
  | 'SALE_ALREADY_VOIDED'
  | 'PRODUCT_NOT_TRACKED'
  | 'DOCUMENT_LOCKED'
  | 'INVOICE_HAS_PAYMENTS'
  | 'PAYMENT_EXCEEDS_DUE'
  | 'CREDIT_LIMIT_EXCEEDED'
  | 'CUSTOMER_HAS_BALANCE'
  | 'PAYMENT_UNAVAILABLE'
  | 'BUSINESS_SUSPENDED'
  | 'SUPPORT_READ_ONLY'
  | 'SUPPORT_ACCESS_ENDED'
  | 'OTP_BLOCKED'
  | 'PROMO_INVALID'
  | 'SHOP_PAUSED'
  | 'PAYMENT_PROVIDER'
  | 'INVALID_SIGNATURE'
  | 'BAD_PAYLOAD'
  | 'INTERNAL';

export class AppError extends Error {
  /** Message à traduire selon la langue de la requête (le français sert de clé). */
  readonly msg: Msg;

  constructor(
    readonly code: ErrorCode,
    message: string | Msg,
    readonly status: HttpStatus = HttpStatus.BAD_REQUEST,
    readonly details?: unknown,
  ) {
    super(t(message));
    this.msg = typeof message === 'string' ? { fr: message } : message;
  }

  static notFound(what = 'Ressource'): AppError {
    return new AppError('NOT_FOUND', msg('{0} introuvable', [msg(what)]), HttpStatus.NOT_FOUND);
  }

  static forbidden(message: string | Msg = 'Action non autorisée'): AppError {
    return new AppError('FORBIDDEN', message, HttpStatus.FORBIDDEN);
  }

  static conflict(message: string | Msg): AppError {
    return new AppError('CONFLICT', message, HttpStatus.CONFLICT);
  }
}

/** Modèle à variantes : on vend, achète ou compte une variante (taille, couleur…), pas le modèle. */
export function variantRequired(name: string) {
  return new AppError('VARIANT_REQUIRED', msg('Choisissez la variante de « {0} » (taille, couleur…)', [name]), 422);
}

/** Fonction ou limite XIM Pro : l'app propose de passer à Pro (details.feature). */
export function proRequired(feature: string, message: string | Msg, details: Record<string, unknown> = {}) {
  return new AppError('PRO_REQUIRED', message, 402, { feature, ...details });
}
