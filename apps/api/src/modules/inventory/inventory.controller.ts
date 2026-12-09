import { weightedCost } from '../purchasing/purchasing.service';
import { Body, Controller, Get, Param, ParseUUIDPipe, Post, Query } from '@nestjs/common';
import { and, asc, desc, eq, lt, sql, SQL } from 'drizzle-orm';
import { z } from 'zod';
import { AuthUser, TenantContext, seesCosts } from '../../shared/auth/auth.types';
import { CurrentTenant, CurrentUser, RequireModule, RequirePermission } from '../../shared/auth/decorators';
import { DbService } from '../../shared/db/db.service';
import { stockMovements, warehouses } from '../../shared/db/schema';
import { AppError } from '../../shared/http/app-error';
import { PageQuery, parse } from '../../shared/http/zod';
import { InventoryService } from './inventory.service';
import { NotificationsService } from '../notifications/notifications.service';
import { newId } from '../../shared/ids';
import { hasPermission } from '@sama360/contracts';
import { listOf, money, msg, plural } from '../../shared/i18n/i18n';

const quantity = z.coerce.number().refine((n) => Number.isFinite(n) && Math.abs(n) < 1e9, 'quantité invalide');

const MovementBody = z
  .object({
    productId: z.string().uuid(),
    type: z.enum(['purchase', 'return', 'adjustment']),
    quantity: quantity.refine((n) => n !== 0, 'la quantité ne peut pas être nulle'),
    unitCost: z.coerce.number().int().min(0).optional(),
    note: z.string().max(500).optional(),
  })
  .refine((m) => m.type === 'adjustment' || m.quantity > 0, {
    message: 'une entrée de stock doit être positive',
    path: ['quantity'],
  });

const CountBody = z.object({
  items: z
    .array(z.object({ productId: z.string().uuid(), counted: quantity.refine((n) => n >= 0, 'quantité ≥ 0') }))
    .min(1)
    .max(500),
  note: z.string().max(500).optional(),
});

const StockQuery = z.object({
  search: z.string().trim().max(80).optional(),
  lowOnly: z
    .enum(['true', 'false'])
    .optional()
    .transform((v) => v === 'true'),
});

@Controller('v1/inventory')
@RequireModule('inventory')
export class InventoryController {
  constructor(
    private readonly dbs: DbService,
    private readonly inventory: InventoryService,
    private readonly notifications: NotificationsService,
  ) {}

  @Get('warehouses')
  @RequirePermission('inventory:read')
  listWarehouses(@CurrentTenant() t: TenantContext) {
    return this.dbs.withTenant(t.businessId, async (tx) => {
      await this.inventory.defaultWarehouse(tx, t.businessId);
      return tx.select().from(warehouses).orderBy(desc(warehouses.isDefault), asc(warehouses.name));
    });
  }

  /**
   * État du stock, produits suivis uniquement : du point de vente choisi, ou de tous les
   * points de vente (somme, avec le détail par point de vente dans byLocation).
   */
  @Get('stock')
  @RequirePermission('inventory:read')
  stock(@CurrentTenant() t: TenantContext, @Query() query: unknown) {
    const q = parse(StockQuery, query);
    return this.dbs.withTenant(t.businessId, async (tx) => {
      const warehouseId = t.locationFilter;
      const search = q.search ? `%${q.search}%` : null;
      const res = await tx.execute(sql`
        SELECT p.id, p.name, p.sku, p.price, p.cost, p.low_stock_threshold,
               -- Une variante sans photo prend celle de son produit (50 ml, 75 ml… du même parfum)
               coalesce(p.image_file_ids[1], (SELECT pp.image_file_ids[1] FROM catalog.products pp WHERE pp.id = p.parent_id))
                 AS image_file_id,
               p.expires_on::text AS expires_on,
               coalesce(sum(sl.on_hand) FILTER (WHERE ${warehouseId}::uuid IS NULL OR sl.warehouse_id = ${warehouseId}), 0)
                 AS on_hand,
               coalesce(jsonb_object_agg(sl.warehouse_id, sl.on_hand) FILTER (WHERE sl.warehouse_id IS NOT NULL), '{}')
                 AS by_location
        FROM catalog.products p
        LEFT JOIN inventory.stock_levels sl ON sl.product_id = p.id
          AND sl.warehouse_id IN (SELECT id FROM inventory.warehouses WHERE archived_at IS NULL)
        WHERE p.deleted_at IS NULL AND p.track_stock AND p.variant_axes IS NULL
          AND (${search}::text IS NULL OR p.name ILIKE ${search})
        GROUP BY p.id
        ORDER BY p.name`);
      type Row = {
        id: string;
        name: string;
        sku: string | null;
        price: string;
        cost: string;
        low_stock_threshold: number;
        image_file_id: string | null;
        expires_on: string | null;
        on_hand: string;
        by_location: Record<string, string | number>;
      };
      const costs = seesCosts(t);
      const items = (res.rows as Row[])
        .map((r) => {
          const qty = Number(r.on_hand);
          const cost = Number(r.cost);
          return {
            productId: r.id,
            name: r.name,
            sku: r.sku,
            imageFileId: r.image_file_id,
            price: Number(r.price),
            cost: costs ? cost : null,
            threshold: r.low_stock_threshold,
            onHand: qty,
            low: qty <= r.low_stock_threshold,
            // Alimentation : date de péremption du stock en rayon
            expiresOn: r.expires_on,
            value: costs ? Math.round(qty * cost) : null,
            byLocation: Object.fromEntries(Object.entries(r.by_location).map(([k, v]) => [k, Number(v)])),
          };
        })
        .filter((r) => !q.lowOnly || r.low);
      return {
        warehouseId,
        items,
        totals: {
          products: items.length,
          lowStock: items.filter((i) => i.low).length,
          stockValue: costs ? items.reduce((s, i) => s + Math.max(0, i.value ?? 0), 0) : null,
        },
      };
    });
  }

  @Get('products/:productId/movements')
  @RequirePermission('inventory:read')
  movements(
    @CurrentTenant() t: TenantContext,
    @Param('productId', ParseUUIDPipe) productId: string,
    @Query() query: unknown,
  ) {
    const q = parse(PageQuery, query);
    return this.dbs.withTenant(t.businessId, async (tx) => {
      const where: SQL[] = [eq(stockMovements.productId, productId)];
      if (q.cursor) where.push(lt(stockMovements.id, q.cursor));
      const rows = await tx
        .select()
        .from(stockMovements)
        .where(and(...where))
        .orderBy(desc(stockMovements.id))
        .limit(q.limit + 1);
      const hasMore = rows.length > q.limit;
      const data = rows.slice(0, q.limit).map((m) => (seesCosts(t) ? m : { ...m, unitCost: null }));
      return { data, nextCursor: hasMore ? data[data.length - 1].id : null };
    });
  }

  /** Entrée de marchandise, retour client ou correction manuelle. */
  @Post('movements')
  @RequirePermission('inventory:write')
  addMovement(@CurrentTenant() t: TenantContext, @CurrentUser() user: AuthUser, @Body() body: unknown) {
    const input = parse(MovementBody, body);
    return this.dbs.withTenant(t.businessId, async (tx) => {
      const product = await this.inventory.trackedProduct(tx, input.productId);
      const warehouseId = await this.inventory.location(tx, t.businessId, t.warehouseId);
      const res = await this.inventory.applyMovement(tx, {
        businessId: t.businessId,
        productId: product.id,
        warehouseId,
        type: input.type,
        quantity: input.quantity,
        unitCost: input.unitCost ?? (input.type === 'purchase' ? product.cost : null),
        note: input.note ?? null,
        createdBy: user.id,
      });
      // Entrée avec un prix d'achat : le coût moyen de l'article est recalculé, comme pour une réception
      if (input.type === 'purchase' && input.unitCost != null && input.unitCost !== product.cost) {
        const cost = weightedCost(res.before, product.cost, input.quantity, input.unitCost);
        await tx.execute(sql`
          UPDATE catalog.products SET cost = ${cost}, updated_at = now(), version = version + 1
          WHERE id = ${product.id}`);
      }
      return { productId: product.id, name: product.name, before: res.before, onHand: res.after };
    });
  }

  /**
   * Inventaire physique : on saisit les quantités comptées, l'écart devient un mouvement. Le comptage
   * est gardé avec la valeur (au prix d'achat) de ce qui manque et de ce qui était en trop ; le gérant
   * est prévenu quand un vendeur trouve des manques.
   */
  @Post('counts')
  @RequirePermission('inventory:write')
  count(@CurrentTenant() t: TenantContext, @CurrentUser() user: AuthUser, @Body() body: unknown) {
    const input = parse(CountBody, body);
    const ids = input.items.map((i) => i.productId);
    if (new Set(ids).size !== ids.length) {
      throw new AppError('VALIDATION_FAILED', 'Un produit apparaît plusieurs fois', 422);
    }
    return this.dbs.withTenant(t.businessId, async (tx) => {
      const warehouseId = await this.inventory.location(tx, t.businessId, t.warehouseId);
      const results: {
        productId: string;
        name: string;
        before: number;
        counted: number;
        delta: number;
        unitCost: number;
      }[] = [];
      for (const item of input.items) {
        const product = await this.inventory.trackedProduct(tx, item.productId);
        const current = await this.inventory.onHand(tx, product.id, warehouseId);
        const delta = Math.round((item.counted - current) * 1000) / 1000;
        if (delta !== 0) {
          await this.inventory.applyMovement(tx, {
            businessId: t.businessId,
            productId: product.id,
            warehouseId,
            type: 'count',
            quantity: delta,
            note: input.note ?? 'Inventaire',
            createdBy: user.id,
          });
        }
        results.push({
          productId: product.id,
          name: product.name,
          before: current,
          counted: item.counted,
          delta,
          unitCost: product.cost ?? 0,
        });
      }
      const missing = Math.round(results.reduce((v, r) => v + (r.delta < 0 ? -r.delta * r.unitCost : 0), 0));
      const extra = Math.round(results.reduce((v, r) => v + (r.delta > 0 ? r.delta * r.unitCost : 0), 0));
      const [{ n }] = (await tx.execute(sql`SELECT count(*)::int AS n FROM inventory.stock_counts`)).rows as {
        n: number;
      }[];
      const id = newId();
      const number = `INV-${new Date().getUTCFullYear()}-${String(n + 1).padStart(4, '0')}`;
      await tx.execute(sql`
        INSERT INTO inventory.stock_counts
          (id, business_id, number, warehouse_id, note, items, counted_lines, missing_value, extra_value, created_by)
        VALUES (${id}, ${t.businessId}, ${number}, ${warehouseId}, ${input.note ?? null}, ${JSON.stringify(results)}::jsonb,
                ${results.length}, ${missing}, ${extra}, ${user.id})`);

      // Des manques trouvés par un vendeur : le propriétaire et le gérant le savent tout de suite
      const short = results.filter((r) => r.delta < 0);
      if (short.length && !hasPermission(t.permissions, 'reports:read')) {
        await this.notifications.push(tx, t.businessId, {
          kind: 'inventory_missing',
          title: plural(
            short.length,
            'Inventaire {1} : {0} article manquant',
            'Inventaire {1} : {0} articles manquants',
            [number],
          ),
          body: msg('{0}{1}', [
            listOf(
              short.slice(0, 4).map((r) => msg('{0} : {1}', [r.name, -r.delta])),
              ' · ',
            ),
            missing > 0 ? msg(' — {0} au prix d’achat', [money(missing)]) : '',
          ]),
          link: `/inventory/counts/${id}`,
          audience: 'reports:read',
          actorId: user.id,
          dedupeKey: `inventory_missing:${id}`,
        });
      }
      const costs = seesCosts(t);
      return {
        id,
        number,
        items: results.map((r) => (costs ? r : { ...r, unitCost: undefined })),
        adjusted: results.filter((r) => r.delta !== 0).length,
        missingValue: costs ? missing : null,
        extraValue: costs ? extra : null,
      };
    });
  }

  /** Inventaires passés, du plus récent au plus ancien. */
  @Get('counts')
  @RequirePermission('inventory:read')
  counts(@CurrentTenant() t: TenantContext) {
    return this.dbs.withTenant(t.businessId, async (tx) => {
      const costs = seesCosts(t);
      const rows = (
        await tx.execute(sql`
          SELECT c.id, c.number, c.note, c.counted_lines, c.missing_value, c.extra_value, c.created_at,
                 coalesce(u.full_name, u.phone) AS by_name,
                 (SELECT count(*) FROM jsonb_array_elements(c.items) e WHERE (e->>'delta')::numeric <> 0)::int AS adjusted
          FROM inventory.stock_counts c LEFT JOIN core.users u ON u.id = c.created_by
          ORDER BY c.created_at DESC LIMIT 50`)
      ).rows as Record<string, unknown>[];
      return rows.map((r) => ({
        id: r.id,
        number: r.number,
        note: r.note ?? null,
        countedLines: Number(r.counted_lines),
        adjusted: Number(r.adjusted),
        missingValue: costs ? Number(r.missing_value) : null,
        extraValue: costs ? Number(r.extra_value) : null,
        createdAt: r.created_at,
        createdByName: r.by_name ?? null,
      }));
    });
  }

  @Get('counts/:id')
  @RequirePermission('inventory:read')
  countDetail(@CurrentTenant() t: TenantContext, @Param('id', ParseUUIDPipe) id: string) {
    return this.dbs.withTenant(t.businessId, async (tx) => {
      const [r] = (
        await tx.execute(sql`
          SELECT c.*, coalesce(u.full_name, u.phone) AS by_name
          FROM inventory.stock_counts c LEFT JOIN core.users u ON u.id = c.created_by WHERE c.id = ${id}`)
      ).rows as Record<string, unknown>[];
      if (!r) throw AppError.notFound('Inventaire');
      const costs = seesCosts(t);
      type Line = {
        productId: string;
        name: string;
        before: number;
        counted: number;
        delta: number;
        unitCost?: number;
      };
      return {
        id: r.id,
        number: r.number,
        note: r.note ?? null,
        createdAt: r.created_at,
        createdByName: r.by_name ?? null,
        missingValue: costs ? Number(r.missing_value) : null,
        extraValue: costs ? Number(r.extra_value) : null,
        items: (r.items as Line[]).map((l) => (costs ? l : { ...l, unitCost: undefined })),
      };
    });
  }

  /**
   * À commander : d'après les ventes des 30 derniers jours (retours déduits), ce qui va manquer
   * dans moins de 7 jours ou est déjà sous le seuil d'alerte. Quantité proposée : de quoi tenir
   * 14 jours (ou remonter à deux fois le seuil pour un article qui se vend peu).
   */
  @Get('reorder')
  @RequirePermission('inventory:read')
  reorder(@CurrentTenant() t: TenantContext) {
    return this.dbs.withTenant(t.businessId, async (tx) => {
      const warehouseId = await this.inventory.location(tx, t.businessId, t.warehouseId);
      const rows = (
        await tx.execute(sql`
          WITH sold AS (
            SELECT i.product_id, sum(i.quantity) AS q
            FROM sales.sale_items i JOIN sales.sales s ON s.id = i.sale_id
            WHERE s.status = 'completed' AND s.sold_at >= now() - interval '30 days'
              AND s.warehouse_id = ${warehouseId} AND i.product_id IS NOT NULL
            GROUP BY 1
          ), back AS (
            SELECT ri.product_id, sum(ri.quantity) AS q
            FROM sales.sale_return_items ri JOIN sales.sale_returns r ON r.id = ri.return_id
            WHERE r.created_at >= now() - interval '30 days' AND r.warehouse_id = ${warehouseId}
            GROUP BY 1
          )
          SELECT p.id, p.name, p.cost, p.low_stock_threshold AS threshold, p.image_file_ids[1] AS image_file_id,
                 coalesce(l.on_hand, 0)::float AS on_hand,
                 greatest(coalesce(sold.q, 0) - coalesce(back.q, 0), 0)::float / 30 AS per_day
          FROM catalog.products p
          LEFT JOIN inventory.stock_levels l ON l.product_id = p.id AND l.warehouse_id = ${warehouseId}
          LEFT JOIN sold ON sold.product_id = p.id
          LEFT JOIN back ON back.product_id = p.id
          WHERE p.deleted_at IS NULL AND p.track_stock AND p.type = 'product'`)
      ).rows as Record<string, unknown>[];
      const costs = seesCosts(t);
      const items = rows
        .map((r) => {
          const onHand = Number(r.on_hand);
          const perDay = Math.round(Number(r.per_day) * 100) / 100;
          const threshold = Number(r.threshold);
          const daysLeft = perDay > 0 ? Math.max(0, Math.floor(onHand / perDay)) : null;
          const urgent = onHand <= threshold || (daysLeft !== null && daysLeft < 7);
          const suggested = Math.max(1, Math.ceil(perDay > 0 ? perDay * 14 - onHand : threshold * 2 - onHand));
          return {
            productId: r.id as string,
            name: r.name as string,
            imageFileId: (r.image_file_id as string) ?? null,
            onHand,
            perDay,
            daysLeft,
            threshold,
            suggested,
            unitCost: costs ? Number(r.cost) : null,
            urgent,
          };
        })
        .filter((i) => i.urgent)
        // Le plus pressé d'abord : rupture, puis ce qui part le plus vite
        .sort((a, b) => (a.daysLeft ?? 999) - (b.daysLeft ?? 999) || b.perDay - a.perDay);
      return {
        items,
        estimatedCost: costs ? items.reduce((v, i) => v + i.suggested * (i.unitCost ?? 0), 0) : null,
      };
    });
  }
}
