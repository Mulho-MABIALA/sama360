import { LoyaltyService } from './loyalty.service';
import { HttpStatus, Injectable } from '@nestjs/common';
import { and, asc, eq, inArray, isNull, sql } from 'drizzle-orm';
import { DbService, Tx } from '../../shared/db/db.service';
import {
  contacts,
  customerLedger,
  expenses,
  PaymentMethod,
  products,
  saleItems,
  salePayments,
  sales,
  users,
} from '../../shared/db/schema';
import { OutboxService } from '../../shared/events/outbox.service';
import { AppError, variantRequired } from '../../shared/http/app-error';
import { newId } from '../../shared/ids';
import { InventoryService } from '../inventory/inventory.service';
import { NotificationsService } from '../notifications/notifications.service';
import { LineInput, priceSale, PricingError, catalogUnitPrice } from './pricing';
import { dayCash } from './cash-flows';
import { resyncSettled } from './settlement';
import { listOf, money, msg } from '../../shared/i18n/i18n';

export interface CreateSaleInput {
  id?: string; // id généré par le mobile : rend la création idempotente (hors ligne)
  customerId?: string | null;
  items: {
    productId?: string | null;
    name?: string;
    quantity: number;
    unitPrice?: number;
    discount?: number;
    extras?: string[];
    serials?: string[];
  }[];
  discount?: number;
  payments: { method: PaymentMethod; amount: number; reference?: string | null }[];
  soldAt?: Date;
  note?: string | null;
  /** Récompenses de fidélité utilisées (chacune = remise du programme, contre ses points). */
  redeemRewards?: number;
  /** Point de vente (déjà résolu par le contrôleur) ; le principal si absent (boutique en ligne). */
  locationId?: string | null;
}

/** Remise d'un gérant signalée au propriétaire : au moins 20 % de la vente et 1 000 F. */
export const BIG_DISCOUNT_SHARE = 0.2;
export const BIG_DISCOUNT_MIN = 1000;
@Injectable()
export class SalesService {
  constructor(
    private readonly dbs: DbService,
    private readonly outbox: OutboxService,
    private readonly inventory: InventoryService,
    private readonly loyalty: LoyaltyService,
    private readonly notifications: NotificationsService,
  ) {}

  /**
   * Enregistre une vente : lignes, paiements, dette éventuelle au carnet de crédit,
   * puis émet sale.completed (le stock est décrémenté par le module inventory).
   * Renvoie { created: false } si une vente avec le même id existe déjà.
   */
  async create(
    businessId: string,
    cashierId: string,
    input: CreateSaleInput,
    opts: { skipStockCheck?: boolean; alertPriceChanges?: boolean; alertDiscounts?: boolean } = {},
  ) {
    return this.dbs.withTenant(businessId, async (tx) => {
      if (input.id) {
        const existing = await this.findFull(tx, input.id);
        if (existing) return { created: false, sale: existing };
      }

      if (input.customerId) await this.assertCustomer(tx, input.customerId);

      // Produits du catalogue (socle) : nom, prix et coût de référence
      const ids = [...new Set(input.items.map((i) => i.productId).filter((x): x is string => !!x))];
      const catalog = ids.length
        ? await tx
            .select({
              id: products.id,
              name: products.name,
              price: products.price,
              wholesalePrice: products.wholesalePrice,
              wholesaleMinQty: products.wholesaleMinQty,
              cost: products.cost,
              trackStock: products.trackStock,
              variantAxes: products.variantAxes,
              extras: products.extras,
              trackSerial: products.trackSerial,
              warrantyMonths: products.warrantyMonths,
            })
            .from(products)
            .where(and(inArray(products.id, ids), isNull(products.deletedAt)))
        : [];
      const byId = new Map(catalog.map((p) => [p.id, p]));
      // Prix de vente changé à la caisse (prix de la fiche ≠ prix tapé) : le gérant en est averti
      const priceChanges: { name: string; quantity: number; normal: number; sold: number; cost: number }[] = [];

      const lines: LineInput[] = input.items.map((it, i) => {
        if (it.productId) {
          const p = byId.get(it.productId);
          if (!p)
            throw new AppError('NOT_FOUND', msg('Produit introuvable (ligne {0})', [i + 1]), HttpStatus.NOT_FOUND);
          if (p.variantAxes?.length) throw variantRequired(p.name);
          // Suppléments (restaurant) : chacun doit exister sur la fiche ; leur prix s'ajoute
          const chosen = (it.extras ?? []).map((name) => {
            const e = (p.extras ?? []).find((x) => x.name.toLowerCase() === name.toLowerCase());
            if (!e)
              throw new AppError(
                'VALIDATION_FAILED',
                msg('« {0} » n’est pas un supplément de « {1} »', [name, p.name]),
                422,
              );
            return e;
          });
          // Téléphonie : un numéro de série (IMEI) par appareil vendu
          const serials = it.serials?.length ? [...new Set(it.serials)] : null;
          if (p.trackSerial) {
            if (!serials || serials.length !== it.quantity) {
              throw new AppError(
                'VALIDATION_FAILED',
                msg('« {0} » : indiquez un numéro de série (IMEI) par appareil vendu', [p.name]),
                422,
                { productId: p.id },
              );
            }
          }
          const warrantyUntil = p.warrantyMonths
            ? (() => {
                const d = new Date(input.soldAt ?? Date.now());
                d.setMonth(d.getMonth() + p.warrantyMonths);
                return d.toISOString().slice(0, 10);
              })()
            : null;
          if (it.unitPrice !== undefined && it.unitPrice !== catalogUnitPrice(p, it.quantity)) {
            priceChanges.push({
              name: p.name,
              quantity: it.quantity,
              normal: catalogUnitPrice(p, it.quantity),
              sold: it.unitPrice,
              cost: p.cost,
            });
          }
          return {
            productId: p.id,
            name: chosen.length ? `${p.name} + ${chosen.map((e) => e.name).join(', ')}`.slice(0, 160) : p.name,
            quantity: it.quantity,
            unitPrice: catalogUnitPrice(p, it.quantity, it.unitPrice) + chosen.reduce((s, e) => s + e.price, 0),
            unitCost: p.cost,
            discount: it.discount ?? 0,
            trackStock: p.trackStock,
            serials,
            warrantyUntil,
          };
        }
        if (!it.name || it.unitPrice === undefined) {
          throw new AppError(
            'VALIDATION_FAILED',
            msg('Ligne {0} : nom et prix requis pour un article libre', [i + 1]),
            422,
          );
        }
        return {
          productId: null,
          name: it.name,
          quantity: it.quantity,
          unitPrice: it.unitPrice,
          unitCost: 0,
          discount: it.discount ?? 0,
          trackStock: false,
        };
      });

      // Fidélité : récompenses utilisées → remise sur la vente (solde vérifié et verrouillé)
      const reward = await this.loyalty.redeemDiscount(tx, input.customerId, input.redeemRewards ?? 0);

      let totals;
      try {
        totals = priceSale(lines, (input.discount ?? 0) + reward.discount);
      } catch (e) {
        if (e instanceof PricingError) throw new AppError('VALIDATION_FAILED', e.msg, 422);
        throw e;
      }

      const paid = input.payments.reduce((s, p) => s + p.amount, 0);
      if (paid > totals.total) {
        throw new AppError('OVERPAYMENT', 'Le montant payé dépasse le total (rendez la monnaie à part)', 422, {
          total: totals.total,
          paid,
        });
      }
      const due = totals.total - paid;
      if (due > 0 && !input.customerId) {
        throw new AppError('CREDIT_REQUIRES_CUSTOMER', 'Choisissez un client pour une vente à crédit', 422, { due });
      }
      // Caisse obligatoire (option du patron) : contrôlée pour les ventes en direct seulement.
      if (!input.soldAt) await this.assertCashOpen(tx, businessId, cashierId);

      // Plafond de crédit : contrôlé pour les ventes en direct. Une vente hors ligne (soldAt fourni)
      // a déjà eu lieu en boutique, on l'enregistre même si elle dépasse le plafond.
      if (due > 0 && !input.soldAt) await this.assertCreditLimit(tx, input.customerId!, due);

      const id = input.id ?? newId();
      const soldAt = saleDate(input.soldAt);
      const warehouseId = await this.inventory.location(tx, businessId, input.locationId);
      // Pas de vente d'un article en rupture. Contrôlé pour les ventes en direct : une vente hors ligne
      // (soldAt fourni) a déjà eu lieu en boutique, et une commande en ligne a été vérifiée à la commande.
      if (!input.soldAt && !opts.skipStockCheck) await this.assertInStock(tx, warehouseId, lines);
      const number = await this.nextNumber(tx, businessId, 'sale', 'VEN', soldAt.getUTCFullYear());

      await tx.insert(sales).values({
        id,
        businessId,
        number,
        customerId: input.customerId ?? null,
        cashierId,
        warehouseId,
        subtotal: totals.subtotal,
        discount: totals.discount,
        total: totals.total,
        paid,
        costTotal: totals.costTotal,
        note: input.note ?? null,
        soldAt,
      });
      await tx.insert(saleItems).values(
        totals.lines.map((l) => ({
          id: newId(),
          businessId,
          saleId: id,
          productId: l.productId,
          name: l.name,
          quantity: l.quantity,
          unitPrice: l.unitPrice,
          unitCost: l.unitCost,
          discount: l.discount,
          total: l.total,
          trackStock: l.trackStock,
          serials: l.serials ?? null,
          warrantyUntil: l.warrantyUntil ?? null,
        })),
      );
      if (input.payments.length) {
        await tx.insert(salePayments).values(
          input.payments.map((p) => ({
            id: newId(),
            businessId,
            saleId: id,
            method: p.method,
            amount: p.amount,
            reference: p.reference ?? null,
            paidAt: soldAt,
          })),
        );
      }
      if (due > 0) {
        await tx.insert(customerLedger).values({
          id: newId(),
          businessId,
          customerId: input.customerId!,
          entryType: 'debt',
          amount: due,
          refType: 'sale',
          refId: id,
          note: number,
          occurredAt: soldAt,
          createdBy: cashierId,
          warehouseId,
        });
      }

      if (due > 0) await resyncSettled(tx, input.customerId);
      if (input.customerId) {
        await this.loyalty.recordSale(tx, {
          businessId,
          customerId: input.customerId,
          saleId: id,
          number,
          total: totals.total,
          redeemedPoints: reward.points,
          settings: reward.settings,
          by: cashierId,
        });
      }

      if (opts.alertPriceChanges && priceChanges.length) {
        const [who] = await tx.select({ name: users.fullName }).from(users).where(eq(users.id, cashierId));
        const lower = priceChanges.some((c) => c.sold < c.normal);
        const loss = priceChanges.some((c) => c.cost > 0 && c.sold < c.cost);
        await this.notifications.push(tx, businessId, {
          kind: 'price_changed',
          title: msg(
            loss ? '{0} a vendu à perte ({1})' : lower ? '{0} a baissé un prix ({1})' : '{0} a changé un prix ({1})',
            [who?.name ?? msg('Un vendeur'), number],
          ),
          body: msg('{0}', [
            listOf(
              priceChanges.map((c) =>
                msg('{0} : {1} au lieu de {2}{3}{4}', [
                  c.name,
                  money(c.sold),
                  money(c.normal),
                  c.quantity !== 1 ? ` (× ${c.quantity})` : '',
                  c.cost > 0 && c.sold < c.cost ? msg(', sous le prix d’achat ({0})', [money(c.cost)]) : '',
                ]),
              ),
              ' · ',
            ),
          ]),
          link: `/sales/${id}`,
          audience: 'sales:void',
          actorId: cashierId,
          dedupeKey: `price_changed:${id}`,
        });
      }

      // Grosse remise faite par un gérant (hors fidélité) : le propriétaire est prévenu
      if (opts.alertDiscounts) {
        const gross = totals.lines.reduce((s, l) => s + Math.round(l.quantity * l.unitPrice), 0);
        const manual = totals.lines.reduce((s, l) => s + l.discount, 0) + (input.discount ?? 0);
        if (manual >= BIG_DISCOUNT_MIN && gross > 0 && manual / gross >= BIG_DISCOUNT_SHARE) {
          const [who] = await tx.select({ name: users.fullName }).from(users).where(eq(users.id, cashierId));
          await this.notifications.push(tx, businessId, {
            kind: 'big_discount',
            title: msg('{0} a fait une remise de {1} % ({2})', [
              who?.name ?? msg('Le gérant'),
              Math.round((manual / gross) * 100),
              number,
            ]),
            body: msg('{0} de remise sur {1}. Total encaissé : {2}.', [
              money(manual),
              money(gross),
              money(totals.total),
            ]),
            link: `/sales/${id}`,
            audience: 'business:update',
            actorId: cashierId,
            dedupeKey: `big_discount:${id}`,
          });
        }
      }

      await this.outbox.record(tx, {
        type: 'sale.completed',
        businessId,
        aggregateId: id,
        actorId: cashierId,
        payload: {
          saleId: id,
          number,
          customerId: input.customerId ?? null,
          warehouseId,
          items: totals.lines.map((l) => ({
            productId: l.productId,
            quantity: l.quantity,
            unitCost: l.unitCost,
            trackStock: l.trackStock,
          })),
          total: totals.total,
          paid,
          due,
        },
      });

      return { created: true, sale: (await this.findFull(tx, id))! };
    });
  }

  /** Annule une vente : stock remis (via sale.voided) et dette annulée au carnet de crédit. */
  async void(businessId: string, actorId: string, saleId: string, reason: string, dayStart: Date = new Date(0)) {
    return this.dbs.withTenant(businessId, async (tx) => {
      const [sale] = await tx.select().from(sales).where(eq(sales.id, saleId)).limit(1).for('update');
      if (!sale) throw AppError.notFound('Vente');
      if (sale.status === 'voided') throw new AppError('SALE_ALREADY_VOIDED', 'Cette vente est déjà annulée', 409);
      const [{ returned }] = (
        await tx.execute(sql`SELECT count(*)::int AS returned FROM sales.sale_returns WHERE sale_id = ${saleId}`)
      ).rows as { returned: number }[];
      await resyncSettled(tx, sale.customerId);
      const [{ settled }] = (await tx.execute(sql`SELECT settled FROM sales.sales WHERE id = ${saleId}`)).rows as {
        settled: string;
      }[];

      /*
       * L'argent se rend aujourd'hui : une vente d'un jour passé, une vente à crédit déjà en partie
       * remboursée ou une vente avec des retours devient un retour complet, daté d'aujourd'hui
       * (la caisse et les ventes du jour baissent aujourd'hui, pas le jour de la vente).
       */
      if (sale.soldAt < dayStart || Number(settled) > 0 || returned > 0) {
        const remaining = await this.remainingLines(tx, saleId);
        if (remaining.length === 0) {
          throw new AppError('CONFLICT', 'Tous les articles de cette vente ont déjà été rendus', 409);
        }
        const [main] = (
          await tx.execute(sql`
            SELECT method FROM sales.sale_payments WHERE sale_id = ${saleId}
            GROUP BY method ORDER BY sum(amount) DESC LIMIT 1`)
        ).rows as { method: string }[];
        await tx.update(sales).set({ voidRequestStatus: null }).where(eq(sales.id, saleId));
        await this.notifyVoidAccepted(tx, businessId, actorId, sale);
        return this.returnIn(
          tx,
          businessId,
          actorId,
          saleId,
          {
            items: remaining,
            method: main?.method ?? 'cash',
            reason: `Annulation : ${reason}`,
          },
          dayStart,
        );
      }

      await tx
        .update(sales)
        .set({ status: 'voided', voidedAt: new Date(), voidReason: reason, voidRequestStatus: null })
        .where(eq(sales.id, saleId));
      await this.notifyVoidAccepted(tx, businessId, actorId, sale);

      const due = sale.total - sale.paid;
      if (due > 0 && sale.customerId) {
        await tx.insert(customerLedger).values({
          id: newId(),
          businessId,
          customerId: sale.customerId,
          entryType: 'adjustment',
          amount: -due,
          refType: 'sale_void',
          refId: sale.id,
          note: `Annulation ${sale.number}`,
          occurredAt: new Date(),
          createdBy: actorId,
          warehouseId: sale.warehouseId,
        });
        await resyncSettled(tx, sale.customerId);
      }

      await this.loyalty.reverseSale(tx, businessId, sale.id, sale.number, actorId);

      const items = await tx.select().from(saleItems).where(eq(saleItems.saleId, saleId));
      await this.outbox.record(tx, {
        type: 'sale.voided',
        businessId,
        aggregateId: sale.id,
        actorId,
        payload: {
          saleId: sale.id,
          number: sale.number,
          customerId: sale.customerId,
          warehouseId: sale.warehouseId,
          items: items.map((i) => ({
            productId: i.productId,
            quantity: i.quantity,
            unitCost: i.unitCost,
            trackStock: i.trackStock,
          })),
          due,
        },
      });
      return (await this.findFull(tx, saleId))!;
    });
  }

  /**
   * Retour de marchandise : le client rapporte une partie de ce qu'il a acheté.
   * Valeur rendue = prix payé par article (remises de ligne et de vente comprises) × quantité.
   * Si la vente a encore une dette, elle baisse d'abord ; le reste est rendu au client
   * (sortie d'argent du moyen choisi, refusée si la caisse du jour n'a pas assez d'espèces).
   * La marchandise revient en stock (événement sale.returned).
   */
  async returnItems(
    businessId: string,
    actorId: string,
    saleId: string,
    input: { items: { saleItemId: string; quantity: number }[]; method?: string | null; reason?: string | null },
    dayStart: Date,
  ) {
    return this.dbs.withTenant(businessId, (tx) => this.returnIn(tx, businessId, actorId, saleId, input, dayStart));
  }

  private async returnIn(
    tx: Tx,
    businessId: string,
    actorId: string,
    saleId: string,
    input: { items: { saleItemId: string; quantity: number }[]; method?: string | null; reason?: string | null },
    dayStart: Date,
  ) {
    {
      const [sale] = await tx.select().from(sales).where(eq(sales.id, saleId)).limit(1).for('update');
      if (!sale) throw AppError.notFound('Vente');
      if (sale.status === 'voided') throw new AppError('SALE_ALREADY_VOIDED', 'Cette vente est annulée', 409);
      const items = await tx.select().from(saleItems).where(eq(saleItems.saleId, saleId));
      const already = new Map(
        (
          (
            await tx.execute(sql`
              SELECT ri.sale_item_id, sum(ri.quantity)::float AS q FROM sales.sale_return_items ri
              JOIN sales.sale_returns r ON r.id = ri.return_id WHERE r.sale_id = ${saleId} GROUP BY 1`)
          ).rows as { sale_item_id: string; q: number }[]
        ).map((r) => [r.sale_item_id, Number(r.q)]),
      );
      // Remise sur toute la vente : répartie au prorata des lignes
      const linesTotal = items.reduce((t, i) => t + i.total, 0);
      const ratio = linesTotal > 0 ? sale.total / linesTotal : 1;

      const wanted = new Map<string, number>();
      for (const l of input.items) wanted.set(l.saleItemId, (wanted.get(l.saleItemId) ?? 0) + l.quantity);
      const lines: {
        item: (typeof items)[number];
        quantity: number;
        amount: number;
        cost: number;
      }[] = [];
      for (const [id, q] of wanted) {
        const item = items.find((i) => i.id === id);
        if (!item) throw new AppError('VALIDATION_FAILED', 'Cet article ne fait pas partie de la vente', 422);
        const sold = Number(item.quantity);
        const left = Math.round((sold - (already.get(id) ?? 0)) * 1000) / 1000;
        if (q > left + 1e-9) {
          throw new AppError(
            'VALIDATION_FAILED',
            left <= 0
              ? msg('« {0} » a déjà été entièrement rendu', [item.name])
              : msg('« {0} » : {1} au plus peut être rendu', [item.name, fmtQty(left)]),
            422,
            { saleItemId: id, left },
          );
        }
        lines.push({
          item,
          quantity: q,
          amount: Math.round((item.total / sold) * q * ratio),
          cost: Math.round(item.unitCost * q),
        });
      }
      const amount = lines.reduce((t, l) => t + l.amount, 0);
      const cost = lines.reduce((t, l) => t + l.cost, 0);

      // La dette restante de cette vente baisse d'abord (ce qui a été remboursé est rendu en argent)
      let debtReduction = 0;
      if (sale.customerId && sale.total > sale.paid) {
        await resyncSettled(tx, sale.customerId);
        const [{ settled }] = (await tx.execute(sql`SELECT settled FROM sales.sales WHERE id = ${saleId}`)).rows as {
          settled: string;
        }[];
        debtReduction = Math.max(0, Math.min(amount, sale.total - sale.paid - Number(settled)));
      }
      const refund = amount - debtReduction;
      const method = refund > 0 ? (input.method ?? 'cash') : null;
      if (refund > 0 && method === 'cash') {
        const { cashOnHand } = await dayCash(tx, dayStart, new Date(dayStart.getTime() + 24 * 3600_000));
        if (cashOnHand < refund) {
          throw new AppError(
            'VALIDATION_FAILED',
            cashOnHand > 0
              ? msg('Il n’y a que {0} en espèces dans la caisse : remboursez {1} avec un autre moyen', [
                  money(cashOnHand),
                  money(refund),
                ])
              : msg('Pas d’espèces dans la caisse aujourd’hui : remboursez {0} avec un autre moyen', [money(refund)]),
            422,
            { available: cashOnHand, refund },
          );
        }
      }

      const [{ n }] = (
        await tx.execute(sql`SELECT count(*)::int AS n FROM sales.sale_returns WHERE sale_id = ${saleId}`)
      ).rows as { n: number }[];
      const returnId = newId();
      const number = `${sale.number}-R${n + 1}`;
      await tx.execute(sql`
        INSERT INTO sales.sale_returns
          (id, business_id, sale_id, number, amount, cost, debt_reduction, refund, method, reason, warehouse_id, created_by)
        VALUES (${returnId}, ${businessId}, ${saleId}, ${number}, ${amount}, ${cost}, ${debtReduction}, ${refund},
                ${method}, ${input.reason?.trim() || null}, ${sale.warehouseId}, ${actorId})`);
      for (const l of lines) {
        await tx.execute(sql`
          INSERT INTO sales.sale_return_items
            (id, business_id, return_id, sale_item_id, product_id, name, quantity, amount, unit_cost, track_stock)
          VALUES (${newId()}, ${businessId}, ${returnId}, ${l.item.id}, ${l.item.productId}, ${l.item.name},
                  ${l.quantity}, ${l.amount}, ${l.item.unitCost}, ${l.item.trackStock})`);
      }
      if (debtReduction > 0) {
        await tx.insert(customerLedger).values({
          id: newId(),
          businessId,
          customerId: sale.customerId!,
          entryType: 'adjustment',
          amount: -debtReduction,
          refType: 'sale_return',
          refId: returnId,
          note: `Retour ${number}`,
          occurredAt: new Date(),
          createdBy: actorId,
          warehouseId: sale.warehouseId,
        });
        await resyncSettled(tx, sale.customerId);
      }
      // Points de fidélité gagnés sur les articles rendus : retirés
      await this.loyalty.reverseReturn(tx, businessId, saleId, number, actorId);
      await this.outbox.record(tx, {
        type: 'sale.returned',
        businessId,
        aggregateId: sale.id,
        actorId,
        payload: {
          saleId: sale.id,
          returnId,
          number,
          customerId: sale.customerId,
          debtReduction,
          warehouseId: sale.warehouseId,
          items: lines.map((l) => ({
            productId: l.item.productId,
            quantity: l.quantity,
            unitCost: l.item.unitCost,
            trackStock: l.item.trackStock,
          })),
        },
      });
      return (await this.findFull(tx, saleId))!;
    }
  }

  /** Lignes d'une vente avec la quantité qu'il reste à rendre (> 0). */
  private async remainingLines(tx: Tx, saleId: string) {
    const rows = (
      await tx.execute(sql`
        SELECT i.id, i.quantity::float - coalesce((SELECT sum(ri.quantity) FROM sales.sale_return_items ri
                                                   WHERE ri.sale_item_id = i.id), 0)::float AS left
        FROM sales.sale_items i WHERE i.sale_id = ${saleId}`)
    ).rows as { id: string; left: number }[];
    return rows
      .filter((r) => Number(r.left) > 1e-9)
      .map((r) => ({ saleItemId: r.id, quantity: Math.round(Number(r.left) * 1000) / 1000 }));
  }

  /** Le vendeur qui avait demandé l'annulation est prévenu. */
  private async notifyVoidAccepted(
    tx: Tx,
    businessId: string,
    actorId: string,
    sale: { id: string; number: string; voidRequestStatus: string | null; voidRequestedBy: string | null },
  ) {
    if (sale.voidRequestStatus === 'pending' && sale.voidRequestedBy && sale.voidRequestedBy !== actorId) {
      await this.notifications.push(tx, businessId, {
        kind: 'void_accepted',
        title: msg('Annulation de {0} acceptée', [sale.number]),
        body: 'La vente est annulée et la marchandise est revenue en stock.',
        link: `/sales/${sale.id}`,
        audience: 'sales:read',
        userId: sale.voidRequestedBy,
        actorId,
        dedupeKey: `void_accepted:${sale.id}`,
      });
    }
  }

  /**
   * Le vendeur demande l'annulation d'une de ses ventes (erreur de saisie, client qui rend l'article…).
   * Les gérants sont prévenus ; eux seuls annulent ou refusent.
   */
  async requestVoid(businessId: string, actorId: string, saleId: string, reason: string, own: boolean) {
    return this.dbs.withTenant(businessId, async (tx) => {
      const [sale] = await tx.select().from(sales).where(eq(sales.id, saleId)).limit(1).for('update');
      if (!sale || (own && sale.cashierId !== actorId)) throw AppError.notFound('Vente');
      if (sale.status === 'voided') throw new AppError('SALE_ALREADY_VOIDED', 'Cette vente est déjà annulée', 409);
      if (sale.voidRequestStatus === 'pending') {
        throw new AppError('CONFLICT', 'Une demande d’annulation est déjà en attente', 409);
      }
      await tx
        .update(sales)
        .set({
          voidRequestStatus: 'pending',
          voidRequestReason: reason,
          voidRequestedBy: actorId,
          voidRequestedAt: new Date(),
          voidRejectReason: null,
        })
        .where(eq(sales.id, saleId));
      const [who] = await tx
        .select({ name: users.fullName, phone: users.phone })
        .from(users)
        .where(eq(users.id, actorId));
      await this.notifications.push(tx, businessId, {
        kind: 'void_request',
        title: msg('Demande d’annulation : {0}', [sale.number]),
        body: msg('{0} · {1}', [who?.name ?? who?.phone ?? msg('Un vendeur'), reason]),
        link: `/sales/${sale.id}`,
        audience: 'sales:void',
        actorId,
        dedupeKey: `void_request:${sale.id}:${Date.now()}`,
      });
      return (await this.findFull(tx, saleId))!;
    });
  }

  /** Le gérant refuse la demande : la vente reste valable, le vendeur est prévenu. */
  async rejectVoid(businessId: string, actorId: string, saleId: string, reason: string | null) {
    return this.dbs.withTenant(businessId, async (tx) => {
      const [sale] = await tx.select().from(sales).where(eq(sales.id, saleId)).limit(1).for('update');
      if (!sale) throw AppError.notFound('Vente');
      if (sale.voidRequestStatus !== 'pending') {
        throw new AppError('CONFLICT', 'Aucune demande d’annulation en attente pour cette vente', 409);
      }
      await tx
        .update(sales)
        .set({ voidRequestStatus: 'rejected', voidRejectReason: reason })
        .where(eq(sales.id, saleId));
      if (sale.voidRequestedBy && sale.voidRequestedBy !== actorId) {
        await this.notifications.push(tx, businessId, {
          kind: 'void_rejected',
          title: msg('Annulation de {0} refusée', [sale.number]),
          body: reason ? msg('Motif : {0}', [reason]) : 'La vente reste valable.',
          link: `/sales/${sale.id}`,
          audience: 'sales:read',
          userId: sale.voidRequestedBy,
          actorId,
          dedupeKey: `void_rejected:${sale.id}:${Date.now()}`,
        });
      }
      return (await this.findFull(tx, saleId))!;
    });
  }

  /** Remboursement d'une dette client (tout ou partie). */
  async recordRepayment(
    businessId: string,
    actorId: string,
    customerId: string,
    input: { amount: number; method: PaymentMethod; note?: string | null },
    warehouseId: string | null = null,
  ) {
    return this.dbs.withTenant(businessId, async (tx) => {
      await this.assertCustomer(tx, customerId, true);
      // Verrou sur le client : deux remboursements simultanés ne peuvent pas dépasser la dette
      await tx.execute(sql`SELECT id FROM contacts.contacts WHERE id = ${customerId} FOR UPDATE`);
      const balance = await this.balance(tx, customerId);
      if (input.amount > balance) {
        throw new AppError('REPAYMENT_EXCEEDS_BALANCE', 'Le montant dépasse la dette du client', 422, { balance });
      }
      const entryId = newId();
      await tx.insert(customerLedger).values({
        id: entryId,
        businessId,
        customerId,
        entryType: 'repayment',
        amount: -input.amount,
        method: input.method,
        note: input.note ?? null,
        occurredAt: new Date(),
        createdBy: actorId,
        warehouseId,
      });
      // Le remboursement règle d'abord les plus anciennes ventes à crédit
      await resyncSettled(tx, customerId);
      await this.outbox.record(tx, {
        type: 'customer.repayment_recorded',
        businessId,
        aggregateId: customerId,
        actorId,
        payload: { entryId, customerId, amount: input.amount, method: input.method },
      });
      return { entryId, balance: balance - input.amount };
    });
  }

  async recordExpense(
    businessId: string,
    actorId: string,
    input: { category: string; amount: number; method?: string | null; note?: string | null; spentAt: string },
    warehouseId: string | null = null,
    dayStart: Date = new Date(new Date().toISOString().slice(0, 10) + 'T00:00:00Z'),
  ) {
    return this.dbs.withTenant(businessId, async (tx) => {
      // Une dépense en espèces sort de la caisse aujourd'hui, même datée d'un autre jour (la date
      // sert au bénéfice de ce jour-là) : pas plus que ce qu'il y a dans la caisse du jour.
      if ((input.method ?? 'cash') === 'cash') {
        const start = dayStart;
        const { cashOnHand } = await dayCash(tx, start, new Date(start.getTime() + 24 * 3600 * 1000));
        if (input.amount > cashOnHand) {
          const left = Math.max(0, cashOnHand);
          throw new AppError(
            'VALIDATION_FAILED',
            left === 0
              ? 'Il n’y a pas d’espèces dans la caisse aujourd’hui : choisissez un autre moyen (Wave, Orange Money…)'
              : msg('Il n’y a que {0} en espèces dans la caisse aujourd’hui', [money(left)]),
            422,
            { available: left },
          );
        }
      }
      const id = newId();
      const [expense] = await tx
        .insert(expenses)
        .values({
          id,
          businessId,
          createdBy: actorId,
          ...input,
          method: input.method ?? null,
          note: input.note ?? null,
          warehouseId,
        })
        .returning();
      await this.outbox.record(tx, {
        type: 'expense.recorded',
        businessId,
        aggregateId: id,
        actorId,
        payload: { expenseId: id, amount: input.amount, category: input.category },
      });
      return expense;
    });
  }

  /** Refuse une nouvelle dette qui ferait dépasser le plafond de crédit du client. */
  /** Option « caisse obligatoire » : refuse la vente si le vendeur n'a pas de caisse ouverte. */
  async assertCashOpen(tx: Tx, businessId: string, userId: string) {
    const r = (
      await tx.execute(sql`
        SELECT b.require_open_cash AS required,
               EXISTS (SELECT 1 FROM sales.cash_sessions c
                       WHERE c.business_id = b.id AND c.user_id = ${userId} AND c.status = 'open'
                         -- La caisse d'hier ne compte plus : elle se ferme d'elle-même à minuit
                         AND c.opened_at >= date_trunc('day', now() + (CASE b.country WHEN 'CG' THEN interval '1 hour'
                                                                                     ELSE interval '0' END))
                                            - (CASE b.country WHEN 'CG' THEN interval '1 hour' ELSE interval '0' END)) AS open
        FROM core.businesses b WHERE b.id = ${businessId}`)
    ).rows[0] as { required: boolean; open: boolean } | undefined;
    if (r?.required && !r.open) {
      throw new AppError('CASH_CLOSED', 'Ouvrez la caisse pour vendre', 409);
    }
  }

  /**
   * Refuse la vente si un article suivi en stock n'a pas assez de quantité au point de vente.
   * Disponible = stock du point de vente, moins les ventes déjà enregistrées mais pas encore sorties
   * du stock (le stock baisse juste après, via l'événement sale.completed). Les niveaux de stock sont
   * verrouillés : deux ventes simultanées du même article passent l'une après l'autre.
   */
  async assertInStock(tx: Tx, warehouseId: string, lines: LineInput[]) {
    const need = new Map<string, { name: string; quantity: number }>();
    for (const l of lines) {
      if (!l.productId || !l.trackStock) continue;
      const prev = need.get(l.productId);
      need.set(l.productId, {
        name: prev?.name ?? l.name.split(' + ')[0]!,
        quantity: Math.round(((prev?.quantity ?? 0) + l.quantity) * 1000) / 1000,
      });
    }
    if (!need.size) return;
    const ids = sql.join(
      [...need.keys()].map((id) => sql`${id}`),
      sql`, `,
    );
    await tx.execute(sql`
      SELECT 1 FROM inventory.stock_levels
      WHERE warehouse_id = ${warehouseId} AND product_id IN (${ids}) FOR UPDATE`);
    const rows = (
      await tx.execute(sql`
        SELECT p.id,
          coalesce((SELECT sl.on_hand FROM inventory.stock_levels sl
                    WHERE sl.product_id = p.id AND sl.warehouse_id = ${warehouseId}), 0)
          - coalesce((SELECT sum(si.quantity) FROM sales.sale_items si
                      JOIN sales.sales s ON s.id = si.sale_id
                      WHERE si.product_id = p.id AND s.warehouse_id = ${warehouseId}
                        AND s.status = 'completed' AND s.created_at > now() - interval '1 hour'
                        AND NOT EXISTS (SELECT 1 FROM inventory.stock_movements m
                                        WHERE m.ref_type = 'sale' AND m.ref_id = s.id AND m.product_id = p.id)), 0)
          AS available
        FROM catalog.products p WHERE p.id IN (${ids})`)
    ).rows as { id: string; available: string }[];
    for (const r of rows) {
      const want = need.get(r.id)!;
      const available = Math.max(0, Number(r.available));
      if (want.quantity > available) {
        const left = Math.floor(available * 1000) / 1000;
        throw new AppError(
          'INSUFFICIENT_STOCK',
          left === 0
            ? msg('« {0} » n’est plus en stock', [want.name])
            : msg('« {0} » : {1} disponible(s) seulement', [want.name, left]),
          422,
          { productId: r.id, available: left },
        );
      }
    }
  }

  async assertCreditLimit(tx: Tx, customerId: string, newDebt: number) {
    const res = await tx.execute(
      sql`SELECT credit_limit, name FROM contacts.contacts WHERE id = ${customerId} FOR UPDATE`,
    );
    const row = res.rows[0] as { credit_limit: string | null; name: string } | undefined;
    if (!row || row.credit_limit === null) return;
    const limit = Number(row.credit_limit);
    const balance = await this.balance(tx, customerId);
    if (balance + newDebt > limit) {
      const available = Math.max(0, limit - balance);
      throw new AppError(
        'CREDIT_LIMIT_EXCEEDED',
        available === 0
          ? msg('{0} a atteint son crédit maximum ({1})', [row.name, money(limit)])
          : msg('Crédit possible pour {0} : {1} au plus (crédit maximum {2})', [
              row.name,
              money(available),
              money(limit),
            ]),
        422,
        { limit, balance, available, requested: newDebt },
      );
    }
  }

  /** Solde dû par un client = somme de son carnet de crédit (source de vérité). */
  async balance(tx: Tx, customerId: string): Promise<number> {
    const res = await tx.execute(
      sql`SELECT coalesce(sum(amount), 0)::bigint AS b FROM sales.customer_ledger WHERE customer_id = ${customerId}`,
    );
    return Number((res.rows[0] as { b: string }).b);
  }

  async findFull(tx: Tx, saleId: string) {
    const [sale] = await tx.select().from(sales).where(eq(sales.id, saleId)).limit(1);
    if (!sale) return null;
    // Les ids UUID v7 suivent l'ordre de saisie : lignes et paiements dans l'ordre du ticket.
    const [items, payments, customer, cashier] = await Promise.all([
      tx.select().from(saleItems).where(eq(saleItems.saleId, saleId)).orderBy(asc(saleItems.id)),
      tx.select().from(salePayments).where(eq(salePayments.saleId, saleId)).orderBy(asc(salePayments.id)),
      sale.customerId
        ? tx
            .select({ id: contacts.id, name: contacts.name, phone: contacts.phone })
            .from(contacts)
            .where(eq(contacts.id, sale.customerId))
            .limit(1)
        : Promise.resolve([]),
      tx.select({ fullName: users.fullName }).from(users).where(eq(users.id, sale.cashierId)).limit(1),
    ]);
    return {
      ...sale,
      due: sale.total - sale.paid,
      // Ce que le client doit encore sur cette vente (après remboursements et retours)
      outstanding: Math.max(0, sale.total - sale.paid - sale.settled),
      customer: customer[0] ?? null,
      cashierName: cashier[0]?.fullName ?? null,
      items: items.map(({ businessId: _b, saleId: _s, ...i }) => i),
      payments: payments.map(({ businessId: _b, saleId: _s, ...p }) => p),
      // Reçu : points gagnés et utilisés avec cette vente, solde du client
      loyalty: await this.loyalty.forSale(tx, saleId, sale.customerId),
      returns: await this.returnsOf(tx, saleId),
    };
  }

  /** Retours d'une vente, du plus ancien au plus récent, avec leurs articles. */
  private async returnsOf(tx: Tx, saleId: string) {
    const rows = (
      await tx.execute(sql`
        SELECT r.id, r.number, r.amount, r.debt_reduction, r.refund, r.method, r.reason, r.created_at,
               u.full_name AS by_name,
               coalesce(json_agg(json_build_object('saleItemId', i.sale_item_id, 'name', i.name,
                 'quantity', i.quantity::float, 'amount', i.amount) ORDER BY i.id)
                 FILTER (WHERE i.id IS NOT NULL), '[]') AS items
        FROM sales.sale_returns r
        LEFT JOIN sales.sale_return_items i ON i.return_id = r.id
        LEFT JOIN core.users u ON u.id = r.created_by
        WHERE r.sale_id = ${saleId}
        GROUP BY r.id, u.full_name ORDER BY r.created_at, r.id`)
    ).rows as Record<string, unknown>[];
    return rows.map((r) => ({
      id: r.id as string,
      number: r.number as string,
      amount: Number(r.amount),
      debtReduction: Number(r.debt_reduction),
      refund: Number(r.refund),
      method: (r.method as string) ?? null,
      reason: (r.reason as string) ?? null,
      createdAt: r.created_at,
      createdByName: (r.by_name as string) ?? null,
      items: r.items as { saleItemId: string; name: string; quantity: number; amount: number }[],
    }));
  }

  private async assertCustomer(tx: Tx, customerId: string, allowDeleted = false) {
    const [c] = await tx
      .select({ id: contacts.id, type: contacts.type, deletedAt: contacts.deletedAt })
      .from(contacts)
      .where(eq(contacts.id, customerId))
      .limit(1);
    if (!c || (!allowDeleted && c.deletedAt)) throw AppError.notFound('Client');
    if (c.type === 'supplier') throw new AppError('VALIDATION_FAILED', 'Ce contact est un fournisseur', 422);
  }

  /** Numéro continu par entreprise, type et année. Verrouillé par la ligne de séquence. */
  private async nextNumber(tx: Tx, businessId: string, key: string, prefix: string, year: number): Promise<string> {
    const res = await tx.execute(sql`
      INSERT INTO sales.sequences (business_id, key, year, last_value) VALUES (${businessId}, ${key}, ${year}, 1)
      ON CONFLICT (business_id, key, year) DO UPDATE SET last_value = sales.sequences.last_value + 1
      RETURNING last_value`);
    const n = (res.rows[0] as { last_value: number }).last_value;
    return `${prefix}-${year}-${String(n).padStart(4, '0')}`;
  }
}

const fmtQty = (q: number) => new Intl.NumberFormat('fr-FR', { maximumFractionDigits: 3 }).format(q);

export const fcfa = (n: number) => `${new Intl.NumberFormat('fr-FR').format(n).replace(/\u202f|\u00a0/g, ' ')} F`;

/** Ventes hors ligne : 90 jours maximum en arrière ; une horloge de téléphone en avance est ramenée à maintenant. */
export const OFFLINE_MAX_AGE_DAYS = 90;

export function saleDate(soldAt: Date | undefined, now = new Date()): Date {
  if (!soldAt) return now;
  if (soldAt.getTime() > now.getTime()) return now;
  if (now.getTime() - soldAt.getTime() > OFFLINE_MAX_AGE_DAYS * 24 * 3600 * 1000) {
    throw new AppError(
      'VALIDATION_FAILED',
      msg('Vente trop ancienne pour être enregistrée (plus de {0} jours)', [OFFLINE_MAX_AGE_DAYS]),
      422,
      { soldAt: soldAt.toISOString() },
    );
  }
  return soldAt;
}
