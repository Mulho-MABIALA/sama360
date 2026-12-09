import { Injectable, Logger } from '@nestjs/common';
import { sql } from 'drizzle-orm';
import { DbService } from '../../shared/db/db.service';
import { newId } from '../../shared/ids';
import { BusinessesService } from '../core/businesses.service';
import { InventoryService } from '../inventory/inventory.service';
import type { PaymentMethod } from '../../shared/db/schema';
import { SalesService } from '../sales/sales.service';

/** Boutique de démonstration : nom, produits, clients et habitudes de vente. */
export const DEMO_OWNER = 'Awa Diop';
export const DEMO_SHOP = 'Boutique Awa';
/** Jours de ventes gardés à jour (le tableau de bord et les rapports ne sont jamais vides). */
export const DEMO_DAYS = 28;

type P = [name: string, category: string, price: number, cost: number, stock: number, extra?: Record<string, unknown>];
const PRODUCTS: P[] = [
  ['Riz parfumé 5 kg', 'Épicerie', 4500, 3800, 60],
  ['Riz brisé 25 kg', 'Épicerie', 15500, 13800, 20],
  ['Huile 1 L', 'Épicerie', 1300, 1050, 80],
  ['Huile 5 L', 'Épicerie', 6000, 5100, 25],
  ['Sucre 1 kg', 'Épicerie', 750, 600, 70],
  ['Lait en poudre 400 g', 'Épicerie', 2250, 1850, 4, { lowStockThreshold: 6 }],
  ['Café Touba 250 g', 'Épicerie', 1000, 700, 40],
  ['Pâtes 500 g', 'Épicerie', 450, 330, 90],
  ['Tomate concentrée 400 g', 'Épicerie', 600, 450, 50],
  ['Lait caillé 1 L', 'Frais', 1200, 900, 18, { expiresIn: 3 }],
  ['Eau minérale 1,5 L', 'Boissons', 350, 250, 120],
  ['Jus de bissap 1 L', 'Boissons', 1000, 600, 30],
  ['Savon de Marseille', 'Hygiène', 400, 280, 60],
  ['Lessive 1 kg', 'Hygiène', 1500, 1150, 3, { lowStockThreshold: 5 }],
  ['Dentifrice', 'Hygiène', 800, 550, 35],
  ['Bougies (paquet)', 'Maison', 500, 350, 45],
];

const CUSTOMERS: [name: string, phone: string, debt?: boolean][] = [
  ['Fatou Ndiaye', '+221770000101', true],
  ['Moussa Fall', '+221770000102'],
  ['Aminata Sow', '+221770000103', true],
  ['Ibrahima Diallo', '+221770000104'],
  ['Mariama Ba', '+221770000105'],
  ['Cheikh Gueye', '+221770000106'],
];

const EXPENSES: [category: string, amount: number, note: string, daysAgo: number][] = [
  ['Transport', 3000, 'Livraison du riz', 2],
  ['Électricité', 15000, 'Facture Senelec', 9],
  ['Transport', 2500, 'Marché Sandaga', 16],
  ['Loyer', 75000, 'Loyer de la boutique', 25],
];

/** Petit générateur pseudo-aléatoire : la même boutique à chaque fois, des ventes qui varient selon le jour. */
function rng(seed: number) {
  let s = seed >>> 0 || 1;
  return () => {
    s ^= s << 13;
    s ^= s >>> 17;
    s ^= s << 5;
    return (s >>> 0) / 4294967296;
  };
}

const DAY = 86_400_000;
const dayKey = (d: Date) => d.toISOString().slice(0, 10);

/**
 * Compte de démonstration (REVIEW_PHONE) : à la connexion, une boutique déjà remplie
 * — produits, stock, clients, crédits, ventes des 4 dernières semaines, dépenses —
 * pour les équipes de validation des magasins d'applications et les démonstrations.
 * Rejouable : les jours sans vente depuis la dernière connexion sont complétés.
 */
@Injectable()
export class DemoService {
  private readonly logger = new Logger(DemoService.name);

  constructor(
    private readonly dbs: DbService,
    private readonly businesses: BusinessesService,
    private readonly inventory: InventoryService,
    private readonly sales: SalesService,
  ) {}

  async ensure(userId: string, now = new Date()): Promise<{ businessId: string; created: boolean; sales: number }> {
    await this.dbs.db.execute(
      sql`UPDATE core.users SET full_name = ${DEMO_OWNER}, updated_at = now() WHERE id = ${userId} AND full_name IS NULL`,
    );
    const [found] = (
      await this.dbs.db.execute(sql`
        SELECT id FROM core.businesses WHERE owner_id = ${userId} AND deleted_at IS NULL
        ORDER BY created_at LIMIT 1`)
    ).rows as { id: string }[];

    let businessId = found?.id;
    const created = !businessId;
    if (!businessId) {
      const res = await this.businesses.create(userId, {
        name: DEMO_SHOP,
        category: 'boutique',
        focus: 'products',
        city: 'Dakar',
        address: 'Sacré-Cœur 3, Dakar',
        phone: '+221770000100',
        country: 'SN',
      });
      businessId = res.business.id;
      await this.fill(businessId, userId, now);
    }
    // XIM Pro tout le temps : toutes les fonctions sont visibles pendant la démonstration
    await this.dbs.db.execute(sql`
      UPDATE core.subscriptions SET plan = 'pro', status = 'active', current_period_end = ${new Date(now.getTime() + 3650 * DAY)}
      WHERE business_id = ${businessId}`);
    const sales = await this.topUpSales(businessId, userId, now);
    this.logger.log(`Démonstration prête (${created ? 'créée' : 'mise à jour'}, ${sales} ventes ajoutées)`);
    return { businessId, created, sales };
  }

  /** Produits, stock, clients, fournisseur et dépenses. */
  private async fill(businessId: string, userId: string, now: Date) {
    await this.dbs.withTenant(businessId, async (tx) => {
      await tx.execute(sql`
        INSERT INTO inventory.warehouses (id, business_id, name, is_default)
        SELECT ${newId()}, ${businessId}, 'Boutique principale', true
        WHERE NOT EXISTS (SELECT 1 FROM inventory.warehouses WHERE is_default AND archived_at IS NULL)`);
      const [wh] = (
        await tx.execute(sql`SELECT id FROM inventory.warehouses WHERE is_default AND archived_at IS NULL LIMIT 1`)
      ).rows as { id: string }[];
      const cats = new Map<string, string>();
      for (const [i, name] of [...new Set(PRODUCTS.map((p) => p[1]))].entries()) {
        const id = newId();
        cats.set(name, id);
        await tx.execute(
          sql`INSERT INTO catalog.categories (id, business_id, name, position) VALUES (${id}, ${businessId}, ${name}, ${i})`,
        );
      }
      for (const [name, cat, price, cost, stock, extra] of PRODUCTS) {
        const id = newId();
        const expires = extra?.expiresIn ? dayKey(new Date(now.getTime() + Number(extra.expiresIn) * DAY)) : null;
        await tx.execute(sql`
          INSERT INTO catalog.products (id, business_id, category_id, name, price, cost, low_stock_threshold, expires_on, published)
          VALUES (${id}, ${businessId}, ${cats.get(cat)!}, ${name}, ${price}, ${cost},
                  ${Number(extra?.lowStockThreshold ?? 5)}, ${expires}, true)`);
        // Stock de départ, il y a un mois (les ventes générées le font baisser)
        await this.inventory.applyMovement(tx, {
          businessId,
          productId: id,
          warehouseId: wh.id,
          type: 'purchase',
          quantity: stock + 40,
          unitCost: cost,
          refType: 'demo',
          refId: id,
          note: 'Stock de départ',
          createdBy: userId,
          occurredAt: new Date(now.getTime() - (DEMO_DAYS + 2) * DAY),
        });
      }
      for (const [name, phone] of CUSTOMERS) {
        await tx.execute(sql`
          INSERT INTO contacts.contacts (id, business_id, type, name, phone, credit_limit)
          VALUES (${newId()}, ${businessId}, 'customer', ${name}, ${phone}, 50000)`);
      }
      await tx.execute(sql`
        INSERT INTO contacts.contacts (id, business_id, type, name, phone, notes)
        VALUES (${newId()}, ${businessId}, 'supplier', 'Sénégal Distribution', '+221338000000', 'Riz, huile, sucre')`);
    });
    for (const [category, amount, note, daysAgo] of EXPENSES) {
      await this.sales.recordExpense(businessId, userId, {
        category,
        amount,
        // Payées par mobile : une dépense en espèces sortirait de la caisse du jour
        method: 'wave',
        note,
        spentAt: dayKey(new Date(now.getTime() - daysAgo * DAY)),
      });
    }
  }

  /** Ventes des DEMO_DAYS derniers jours, pour chaque jour qui n'en a pas encore. */
  private async topUpSales(businessId: string, userId: string, now: Date): Promise<number> {
    const { items, customers, days } = await this.dbs.withTenant(businessId, async (tx) => ({
      items: (
        await tx.execute(sql`
          SELECT id, price FROM catalog.products WHERE deleted_at IS NULL AND parent_id IS NULL ORDER BY name`)
      ).rows as { id: string; price: number }[],
      customers: (
        await tx.execute(sql`
          SELECT id, name FROM contacts.contacts WHERE type = 'customer' AND deleted_at IS NULL ORDER BY name`)
      ).rows as { id: string; name: string }[],
      days: new Set(
        (
          (
            await tx.execute(sql`
              SELECT DISTINCT to_char(sold_at, 'YYYY-MM-DD') AS d FROM sales.sales
              WHERE sold_at > ${new Date(now.getTime() - DEMO_DAYS * DAY)}`)
          ).rows as { d: string }[]
        ).map((r) => r.d),
      ),
    }));
    if (items.length === 0) return 0;
    const debtors = new Set(CUSTOMERS.filter((c) => c[2]).map((c) => c[0]));
    let count = 0;
    for (let ago = DEMO_DAYS - 1; ago >= 0; ago--) {
      const day = new Date(now.getTime() - ago * DAY);
      const key = dayKey(day);
      if (days.has(key)) continue;
      const rand = rng(Number(key.replace(/-/g, '')));
      const weekend = [0, 6].includes(day.getUTCDay());
      const n = 4 + Math.floor(rand() * 5) + (weekend ? 3 : 0);
      for (let i = 0; i < n; i++) {
        // Heures d'ouverture, avec un pic en fin d'après-midi ; jamais dans le futur
        const hour = rand() < 0.45 ? 17 + Math.floor(rand() * 3) : 8 + Math.floor(rand() * 9);
        const soldAt = new Date(
          `${key}T${String(hour).padStart(2, '0')}:${String(Math.floor(rand() * 60)).padStart(2, '0')}:00Z`,
        );
        if (soldAt.getTime() > now.getTime() - 5 * 60_000) continue;
        const lines = new Map<string, number>();
        for (let k = 1 + Math.floor(rand() * 3); k > 0; k--) {
          const p = items[Math.floor(rand() * items.length)];
          lines.set(p.id, (lines.get(p.id) ?? 0) + 1 + (rand() < 0.25 ? 1 : 0));
        }
        const total = [...lines].reduce((s, [id, q]) => s + items.find((p) => p.id === id)!.price * q, 0);
        const r = rand();
        const customer = r < 0.3 ? customers[Math.floor(rand() * customers.length)] : undefined;
        // Crédit : quelques ventes des clients habitués à payer plus tard (anciennes surtout)
        const credit = !!customer && debtors.has(customer.name) && ago > 2 && rand() < 0.5;
        const method = r < 0.55 ? 'cash' : r < 0.85 ? 'wave' : 'orange_money';
        const paid = credit ? Math.floor(total / 2 / 100) * 100 : total;
        await this.sales.create(
          businessId,
          userId,
          {
            id: newId(),
            customerId: customer?.id ?? null,
            items: [...lines].map(([productId, quantity]) => ({ productId, quantity })),
            payments: paid > 0 ? [{ method: method as PaymentMethod, amount: paid }] : [],
            soldAt,
          },
          { skipStockCheck: true },
        );
        count++;
      }
    }
    return count;
  }
}
