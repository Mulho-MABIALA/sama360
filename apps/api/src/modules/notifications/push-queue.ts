import { wake } from '../../shared/events/adaptive-poller';
import { sql } from 'drizzle-orm';
import { env } from '../../shared/config/env';
import type { Tx } from '../../shared/db/db.service';

/**
 * Notifications envoyées aussi sur le téléphone (ou le navigateur). Les autres (astuces,
 * premiers pas) restent dans la cloche de l'app.
 */
export const PUSH_KINDS = new Set([
  'announcement',
  'support_view',
  'feedback_reply',
  'shop_order',
  'appointment_online',
  'stock_low',
  'credit_stale',
  'invoices_overdue',
  'sale_voided',
  'price_changed',
  'day_summary',
  'inventory_missing',
  'cash_open',
  'cash_open_team',
  'cash_close_tonight',
  'appointments_today',
  'document_expiring',
  'weekly_report',
  'pro_active',
  'pro_rejected',
  'pro_ending',
  'pro_ended',
  'referral_reward',
  'referral_progress',
  'void_request',
  'void_accepted',
  'void_rejected',
  'cash_gap',
  'stock_expiring',
  'purchase_expected',
  'new_device',
  'stock_out',
  'big_discount',
  'supplier_debt',
  'shop_order_waiting',
  'courier_cash',
  'member_joined',
  'no_sales_today',
  'free_limit',
  'monthly_report',
]);

/** Met une notification dans la file d'envoi push (même transaction que sa création). */
export async function enqueuePush(tx: Tx, businessId: string, notificationId: string, kind: string) {
  if (!PUSH_KINDS.has(kind) || !env().FCM_SERVICE_ACCOUNT) return;
  await tx.execute(sql`
    INSERT INTO core.push_queue (notification_id, business_id) VALUES (${notificationId}, ${businessId})
    ON CONFLICT DO NOTHING`);
  wake('push');
}
