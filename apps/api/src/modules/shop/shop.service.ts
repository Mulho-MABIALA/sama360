import { readableOnWhite } from '../../shared/color';
import { Injectable } from '@nestjs/common';
import { sql } from 'drizzle-orm';
import { DbService, Tx } from '../../shared/db/db.service';
import { FilesService } from '../files/files.service';
import { OutboxService } from '../../shared/events/outbox.service';
import { AppError, variantRequired } from '../../shared/http/app-error';
import { newId } from '../../shared/ids';
import { COUNTRIES, CountryCode, countryOf, payHint, tenantCountry } from '../../shared/countries';
import { normalizePhone } from '../../shared/phone';
import { catalogUnitPrice } from '../sales/pricing';
import { TIME_ZONE } from '../sales/reports';
import { fcfa, SalesService } from '../sales/sales.service';
import { msg, money } from '../../shared/i18n/i18n';

export type ShopOrderStatus = 'new' | 'confirmed' | 'ready' | 'delivering' | 'completed' | 'cancelled';
export type PayMethod =
  'cash' | 'wave' | 'orange_money' | 'free_money' | 'mtn_momo' | 'moov_money' | 'airtel_money' | 'card';

/** Étapes possibles depuis chaque statut. */
export const TRANSITIONS: Record<ShopOrderStatus, ShopOrderStatus[]> = {
  new: ['confirmed', 'cancelled'],
  confirmed: ['ready', 'delivering', 'completed', 'cancelled'],
  ready: ['delivering', 'completed', 'cancelled'],
  delivering: ['completed', 'cancelled'],
  completed: [],
  cancelled: [],
};

export const STATUS_LABELS: Record<ShopOrderStatus, string> = {
  new: 'Nouvelle',
  confirmed: 'Confirmée',
  ready: 'Prête',
  delivering: 'En livraison',
  completed: 'Livrée',
  cancelled: 'Annulée',
};

export function canMove(from: ShopOrderStatus, to: ShopOrderStatus, mode: 'pickup' | 'delivery'): boolean {
  if (to === 'delivering' && mode !== 'delivery') return false;
  return TRANSITIONS[from].includes(to);
}

export const DAYS = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'] as const;
export type Day = (typeof DAYS)[number];
export type Hours = Partial<Record<Day, { open: string; close: string } | null>>;
export type Zone = { name: string; fee: number };
export type Socials = { instagram?: string | null; facebook?: string | null; tiktok?: string | null };
export const SHOP_PAY = [
  'cash',
  'wave',
  'orange_money',
  'free_money',
  'mtn_momo',
  'moov_money',
  'airtel_money',
] as const;
export type ShopPay = (typeof SHOP_PAY)[number];
const PAY_LABEL: Record<ShopPay, string> = {
  cash: 'Espèces',
  wave: 'Wave',
  orange_money: 'Orange Money',
  free_money: 'Free Money',
  mtn_momo: 'MTN MoMo',
  moov_money: 'Moov Money',
  airtel_money: 'Airtel Money',
};

/** Mots réservés : ne peuvent pas servir d'adresse de boutique. */
const RESERVED = new Set(['admin', 'app', 'api', 'v1', 'xim', 'sama360', 'support', 'aide', 'boutique', 'shop', 'www']);

export interface SettingsInput {
  enabled?: boolean;
  zones?: Zone[];
  freeDeliveryFrom?: number | null;
  deliveryDelay?: string | null;
  hours?: Hours | null;
  paused?: boolean;
  pauseMessage?: string | null;
  payMethods?: ShopPay[];
  policy?: string | null;
  socials?: Socials;
  announcement?: string | null;
  hideOutOfStock?: boolean;
  title?: string | null;
  tagline?: string | null;
  description?: string | null;
  whatsapp?: string | null;
  pickup?: boolean;
  delivery?: boolean;
  deliveryFee?: number;
  deliveryZone?: string | null;
  minOrder?: number;
}

export interface PlaceOrderInput {
  id: string;
  customerName: string;
  customerPhone: string;
  mode: 'pickup' | 'delivery';
  address?: string | null;
  note?: string | null;
  zone?: string | null;
  payMethod?: ShopPay | null;
  items: { productId: string; quantity: number }[];
}

type Row = Record<string, unknown>;

export interface ShopSettings {
  enabled: boolean;
  title: string | null;
  /** Phrase d'accroche en grand sur la couverture. */
  tagline: string | null;
  coverFileId: string | null;
  description: string | null;
  whatsapp: string | null;
  pickup: boolean;
  delivery: boolean;
  deliveryFee: number;
  deliveryZone: string | null;
  minOrder: number;
  /** Zones avec leur prix ; vide : un seul prix de livraison. */
  zones: Zone[];
  freeDeliveryFrom: number | null;
  deliveryDelay: string | null;
  hours: Hours | null;
  /** En pause (congés, rupture) : la page reste visible, les commandes sont suspendues. */
  paused: boolean;
  pauseMessage: string | null;
  payMethods: ShopPay[];
  policy: string | null;
  socials: Socials;
  announcement: string | null;
  hideOutOfStock: boolean;
}

/** « 771112233 » → « 77 111 22 33 » (découpage du pays) ; un numéro inattendu reste tel quel. */
function prettyLocal(v: string | null | undefined, groups: number[]): string | null {
  if (!v) return null;
  const d = v.replace(/\D/g, '');
  if (d.length !== groups.reduce((t, g) => t + g, 0)) return v;
  let i = 0;
  return groups.map((g) => d.slice(i, (i += g))).join(' ');
}

/** Ouvert maintenant d'après les horaires (heure du pays de la boutique) ; null sans horaires. */
export function openNow(hours: Hours | null, timeZone: string, now = new Date()): boolean | null {
  if (!hours || !Object.keys(hours).length) return null;
  const parts = new Intl.DateTimeFormat('en-GB', {
    timeZone,
    weekday: 'short',
    hour: '2-digit',
    minute: '2-digit',
    hourCycle: 'h23',
  }).formatToParts(now);
  const wd = parts
    .find((p) => p.type === 'weekday')!
    .value.toLowerCase()
    .slice(0, 3) as Day;
  const hm = `${parts.find((p) => p.type === 'hour')!.value}:${parts.find((p) => p.type === 'minute')!.value}`;
  const d = hours[wd];
  if (!d) return false;
  return d.close > d.open ? hm >= d.open && hm < d.close : hm >= d.open || hm < d.close;
}

/** Frais de livraison d'une commande : zone choisie, ou prix unique ; offerte au-delà du seuil. */
export function deliveryFeeFor(s: ShopSettings, subtotal: number, zone?: string | null): number {
  const base = s.zones.length ? (s.zones.find((z) => z.name === zone)?.fee ?? 0) : s.deliveryFee;
  return s.freeDeliveryFrom != null && subtotal >= s.freeDeliveryFrom ? 0 : base;
}
const EXTRA_DEFAULTS = {
  zones: [] as Zone[],
  freeDeliveryFrom: null,
  deliveryDelay: null,
  hours: null,
  paused: false,
  pauseMessage: null,
  payMethods: ['cash'] as ShopPay[],
  policy: null,
  socials: {} as Socials,
  announcement: null,
  hideOutOfStock: false,
};
const year = () => new Date().getUTCFullYear();
const MAX_SHOWN_STOCK = 99;

/** Boutique en ligne : catalogue public, commandes des clients et leur suivi par le commerçant. */
@Injectable()
export class ShopService {
  constructor(
    private readonly dbs: DbService,
    private readonly outbox: OutboxService,
    private readonly sales: SalesService,
    private readonly files: FilesService,
  ) {}

  // ------------------------------------------------------------------ public

  /** Entreprise d'une boutique ouverte (abonnement Pro en cours), d'après son adresse (slug). Sinon 404. */
  async resolve(slug: string): Promise<{
    id: string;
    name: string;
    phone: string | null;
    address: string | null;
    city: string | null;
    logoFileId: string | null;
    brandColor: string | null;
    country: CountryCode;
    payAccounts: Record<string, { number?: string; link?: string }>;
  }> {
    const [b] = (
      await this.dbs.transaction((tx) =>
        tx.execute(sql`
          SELECT id, name, phone, address, city, logo_file_id, brand_color, country, settings->'payAccounts' AS pay_accounts FROM core.businesses
          WHERE (slug = ${slug.toLowerCase()} OR id = (SELECT o.business_id FROM core.business_old_slugs o WHERE o.slug = ${slug.toLowerCase()}))
            AND deleted_at IS NULL AND suspended_at IS NULL
            AND EXISTS (SELECT 1 FROM core.subscriptions s WHERE s.business_id = core.businesses.id
                        AND s.plan = 'pro' AND s.current_period_end > now())`),
      )
    ).rows as Row[];
    if (!b) throw AppError.notFound('Boutique');
    return {
      id: b.id as string,
      name: b.name as string,
      phone: (b.phone as string) ?? null,
      address: (b.address as string) ?? null,
      city: (b.city as string) ?? null,
      logoFileId: (b.logo_file_id as string) ?? null,
      brandColor: b.brand_color ? readableOnWhite(b.brand_color as string) : null,
      country: countryOf(b.country as string).code,
      payAccounts: (b.pay_accounts as Record<string, { number?: string; link?: string }> | null) ?? {},
    };
  }

  /** Vitrine publique : réglages, catégories et produits publiés avec leur disponibilité. */
  async storefront(slug: string) {
    const b = await this.resolve(slug);
    return this.dbs.withTenant(b.id, async (tx) => {
      const settings = await this.settingsRow(tx);
      if (!settings.enabled) throw AppError.notFound('Boutique');
      const products = (
        await tx.execute(sql`
          SELECT p.id, p.name, p.price, p.unit, p.category_id, p.image_file_ids[1] AS image_file_id,
                 p.image_file_ids AS images, p.track_stock,
                 p.wholesale_price, p.wholesale_min_qty, coalesce(sum(sl.on_hand), 0) AS on_hand,
                 p.parent_id, p.options, p.variant_axes, p.pack_name, p.pack_size,
                 p.description, p.compare_price, p.featured
          FROM catalog.products p
          LEFT JOIN inventory.stock_levels sl ON sl.product_id = p.id
          WHERE p.published AND p.deleted_at IS NULL
          GROUP BY p.id ORDER BY lower(p.name)`)
      ).rows as Row[];
      const usedCategories = new Set(products.map((p) => p.category_id).filter(Boolean));
      const booking = (await tx.execute(sql`SELECT online_enabled FROM sales.booking_settings`)).rows[0] as
        Row | undefined;
      const categories = (await tx.execute(sql`SELECT id, name FROM catalog.categories ORDER BY position, lower(name)`))
        .rows as Row[];
      return {
        shop: {
          slug: slug.toLowerCase(),
          name: settings.title || b.name,
          businessName: b.name,
          tagline: settings.tagline,
          coverFileId: settings.coverFileId,
          description: settings.description,
          whatsapp: settings.whatsapp ?? b.phone,
          address: [b.address, b.city].filter(Boolean).join(', ') || null,
          logoFileId: b.logoFileId,
          brandColor: b.brandColor,
          pickup: settings.pickup,
          delivery: settings.delivery,
          deliveryFee: settings.deliveryFee,
          deliveryZone: settings.deliveryZone,
          minOrder: settings.minOrder,
          zones: settings.zones,
          freeDeliveryFrom: settings.freeDeliveryFrom,
          deliveryDelay: settings.deliveryDelay,
          hours: settings.hours,
          openNow: openNow(settings.hours, TIME_ZONE[b.country] ?? 'Africa/Dakar'),
          paused: settings.paused,
          pauseMessage: settings.pauseMessage,
          // Moyens de paiement acceptés, avec le numéro ou le lien du commerçant pour payer d'avance
          payMethods: settings.payMethods.map((m) => ({
            key: m,
            label: PAY_LABEL[m],
            number: prettyLocal(b.payAccounts[m]?.number, COUNTRIES[b.country].groups),
            link: b.payAccounts[m]?.link ?? null,
          })),
          policy: settings.policy,
          socials: settings.socials,
          announcement: settings.announcement,
          // Réservation en ligne ouverte : lien « Prendre rendez-vous » sur la vitrine
          booking: booking?.online_enabled === true,
          // Pays : exemple de numéro et moyens de paiement affichés sur la page
          country: b.country,
          phoneExample: COUNTRIES[b.country].example,
          phoneDial: COUNTRIES[b.country].dial,
          payHint: payHint(COUNTRIES[b.country]),
        },
        categories: categories.filter((c) => usedCategories.has(c.id)).map((c) => ({ id: c.id, name: c.name })),
        products: (() => {
          const view = (p: Row) => {
            const tracked = p.track_stock as boolean;
            const onHand = Number(p.on_hand);
            return {
              id: p.id as string,
              name: p.name as string,
              price: Number(p.price),
              unit: p.unit,
              categoryId: p.category_id ?? null,
              imageFileId: (p.image_file_id as string | null) ?? null,
              // Galerie : toutes les photos, la principale d'abord
              images: (p.images as string[] | null) ?? [],
              wholesalePrice: p.wholesale_price === null ? null : Number(p.wholesale_price),
              wholesaleMinQty: p.wholesale_min_qty === null ? null : Number(p.wholesale_min_qty),
              // Conditionnement : le client peut commander « 1 carton (24) »
              packName: (p.pack_name as string | null) ?? null,
              packSize: p.pack_size === null ? null : Number(p.pack_size),
              available: !tracked || onHand > 0,
              description: (p.description as string | null) ?? null,
              comparePrice: p.compare_price == null ? null : Number(p.compare_price),
              featured: p.featured === true,
              // Quantité maximale commandable (le stock exact n'est pas affiché au public)
              maxQuantity: tracked ? Math.max(0, Math.min(MAX_SHOWN_STOCK, Math.floor(onHand))) : MAX_SHOWN_STOCK,
            };
          };
          // Variantes rangées sous leur modèle : le client choisit la taille ou la couleur sur la fiche
          const children = new Map<string, Row[]>();
          for (const p of products) {
            if (p.parent_id) children.set(p.parent_id as string, [...(children.get(p.parent_id as string) ?? []), p]);
          }
          const all = products
            .filter((p) => !p.parent_id)
            .flatMap((p) => {
              if (!p.variant_axes) return [view(p)];
              const vs = (children.get(p.id as string) ?? []).map((c) => {
                const v = view(c);
                return {
                  ...v,
                  imageFileId: v.imageFileId ?? (p.image_file_id as string | null) ?? null,
                  options: c.options,
                };
              });
              if (!vs.length) return [];
              const base = view(p);
              return [
                {
                  ...base,
                  price: Math.min(...vs.map((v) => v.price)),
                  priceFrom: new Set(vs.map((v) => v.price)).size > 1,
                  available: vs.some((v) => v.available),
                  maxQuantity: 0,
                  variantAxes: p.variant_axes,
                  variants: vs,
                },
              ];
            });
          // Réglage « masquer les produits épuisés » ; mis en avant d'abord
          return all
            .filter((p) => !settings.hideOutOfStock || p.available)
            .sort((a, z) => Number(z.featured) - Number(a.featured));
        })(),
      };
    });
  }

  /** Commande d'un client sur la page publique. Idempotente sur l'identifiant envoyé par la page. */
  async place(slug: string, input: PlaceOrderInput) {
    const b = await this.resolve(slug);
    const phone = normalizePhone(input.customerPhone, b.country);
    if (!phone) throw new AppError('PHONE_INVALID', 'Numéro de téléphone invalide', 422);
    // Livraison et contact dans le pays de la boutique : pas de numéro étranger
    const home = COUNTRIES[b.country];
    if (!phone.startsWith(`+${home.dial}`)) {
      const of = { SN: 'du Sénégal', CI: 'de Côte d’Ivoire', CG: 'du Congo' }[b.country];
      throw new AppError('PHONE_INVALID', msg('Entrez un numéro {0} (+{1})', [of, home.dial]), 422);
    }
    return this.dbs.withTenant(b.id, async (tx) => {
      const existing = await this.findOrder(tx, input.id);
      if (existing) return { created: false, order: this.publicView(existing) };

      const settings = await this.settingsRow(tx);
      if (!settings.enabled) throw AppError.notFound('Boutique');
      if (settings.paused) {
        throw new AppError(
          'SHOP_PAUSED',
          settings.pauseMessage || 'La boutique ne prend pas de commandes pour le moment',
          409,
        );
      }
      if (input.payMethod && !settings.payMethods.includes(input.payMethod)) {
        throw new AppError('VALIDATION_FAILED', 'Ce moyen de paiement n’est pas accepté par la boutique', 422);
      }
      const zone = input.mode === 'delivery' && settings.zones.length ? (input.zone ?? '').trim() : null;
      if (zone !== null && !settings.zones.some((z) => z.name === zone)) {
        throw new AppError('VALIDATION_FAILED', 'Choisissez votre zone de livraison', 422);
      }
      if (input.mode === 'delivery' && !settings.delivery) {
        throw new AppError('VALIDATION_FAILED', 'Cette boutique ne livre pas : choisissez le retrait', 422);
      }
      if (input.mode === 'pickup' && !settings.pickup) {
        throw new AppError(
          'VALIDATION_FAILED',
          'Cette boutique ne propose pas le retrait : choisissez la livraison',
          422,
        );
      }
      if (input.mode === 'delivery' && !(input.address ?? '').trim()) {
        throw new AppError('VALIDATION_FAILED', 'Indiquez l’adresse de livraison', 422);
      }

      const ids = [...new Set(input.items.map((i) => i.productId))];
      if (ids.length !== input.items.length) {
        throw new AppError('VALIDATION_FAILED', 'Un produit apparaît plusieurs fois', 422);
      }
      const found = (
        await tx.execute(sql`
          SELECT p.id, p.name, p.price, p.wholesale_price, p.wholesale_min_qty, p.track_stock,
                 p.variant_axes IS NOT NULL AS has_variants,
                 coalesce((SELECT sum(on_hand) FROM inventory.stock_levels sl WHERE sl.product_id = p.id), 0) AS on_hand
          FROM catalog.products p
          WHERE p.id IN (${sql.join(
            ids.map((i) => sql`${i}`),
            sql`, `,
          )}) AND p.published AND p.deleted_at IS NULL`)
      ).rows as Row[];
      const byId = new Map(found.map((p) => [p.id as string, p]));
      const lines = input.items.map((it) => {
        const p = byId.get(it.productId);
        if (!p) throw new AppError('NOT_FOUND', 'Un produit n’est plus disponible : actualisez la page', 404);
        if (p.has_variants) throw variantRequired(p.name as string);
        if (p.track_stock && Number(p.on_hand) < it.quantity) {
          const left = Math.max(0, Math.floor(Number(p.on_hand)));
          throw new AppError(
            'VALIDATION_FAILED',
            left === 0
              ? msg('« {0} » n’est plus en stock', [p.name])
              : msg('« {0} » : {1} disponible(s) seulement', [p.name, left]),
            422,
            { productId: p.id, available: left },
          );
        }
        const unitPrice = catalogUnitPrice(
          {
            price: Number(p.price),
            wholesalePrice: p.wholesale_price === null ? null : Number(p.wholesale_price),
            wholesaleMinQty: p.wholesale_min_qty === null ? null : Number(p.wholesale_min_qty),
          },
          it.quantity,
        );
        return {
          productId: p.id as string,
          name: p.name as string,
          quantity: it.quantity,
          unitPrice,
          total: Math.round(it.quantity * unitPrice),
        };
      });
      const subtotal = lines.reduce((s, l) => s + l.total, 0);
      if (subtotal < settings.minOrder) {
        throw new AppError('VALIDATION_FAILED', msg('Commande minimum : {0}', [money(settings.minOrder)]), 422, {
          minOrder: settings.minOrder,
        });
      }
      const deliveryFee = input.mode === 'delivery' ? deliveryFeeFor(settings, subtotal, zone) : 0;
      const contactId = await this.contactFor(tx, b.id, input.customerName.trim(), phone);
      const number = await this.nextNumber(tx, b.id);

      await tx.execute(sql`
        INSERT INTO shop.orders
          (id, business_id, number, status, customer_name, customer_phone, contact_id, mode, address, note,
           subtotal, delivery_fee, total, zone, pay_method)
        VALUES (${input.id}, ${b.id}, ${number}, 'new', ${input.customerName.trim()}, ${phone}, ${contactId},
                ${input.mode}, ${input.mode === 'delivery' ? input.address!.trim() : null}, ${input.note?.trim() || null},
                ${subtotal}, ${deliveryFee}, ${subtotal + deliveryFee}, ${zone}, ${input.payMethod ?? null})`);
      for (const [i, l] of lines.entries()) {
        await tx.execute(sql`
          INSERT INTO shop.order_lines (id, business_id, order_id, position, product_id, name, quantity, unit_price, total)
          VALUES (${newId()}, ${b.id}, ${input.id}, ${i}, ${l.productId}, ${l.name}, ${l.quantity}, ${l.unitPrice}, ${l.total})`);
      }
      await this.outbox.record(tx, {
        type: 'shop.order_placed',
        businessId: b.id,
        aggregateId: input.id,
        actorId: null,
        payload: {
          orderId: input.id,
          number,
          total: subtotal + deliveryFee,
          customerName: input.customerName.trim(),
          customerPhone: phone,
          mode: input.mode,
        },
      });
      return { created: true, order: this.publicView((await this.findOrder(tx, input.id))!) };
    });
  }

  /** Suivi de commande pour le client (l'identifiant n'est pas devinable). */
  async track(slug: string, orderId: string) {
    const b = await this.resolve(slug);
    return this.dbs.withTenant(b.id, async (tx) => {
      const o = await this.findOrder(tx, orderId);
      if (!o) throw AppError.notFound('Commande');
      return this.publicView(o);
    });
  }

  // ------------------------------------------------------------------ commerçant

  overview(businessId: string) {
    return this.dbs.withTenant(businessId, async (tx) => {
      const settings = await this.settingsRow(tx);
      const [b] = (
        await tx.execute(sql`
          SELECT slug, logo_file_id, settings->'payAccounts' AS pay_accounts FROM core.businesses WHERE id = ${businessId}`)
      ).rows as Row[];
      const [stats] = (
        await tx.execute(sql`
          SELECT count(*) FILTER (WHERE status = 'new')::int AS new_orders,
                 count(*) FILTER (WHERE status IN ('confirmed', 'ready', 'delivering'))::int AS open_orders,
                 count(*) FILTER (WHERE status = 'completed' AND completed_at >= date_trunc('month', now()))::int AS month_orders,
                 coalesce(sum(total) FILTER (WHERE status = 'completed' AND completed_at >= date_trunc('month', now())), 0)::bigint AS month_revenue
          FROM shop.orders`)
      ).rows as Row[];
      const [p] = (
        await tx.execute(sql`
          SELECT count(*) FILTER (WHERE published)::int AS published, count(*)::int AS total,
                 count(*) FILTER (WHERE published AND cardinality(image_file_ids) = 0)::int AS no_photo,
                 count(*) FILTER (WHERE published AND featured)::int AS featured
          FROM catalog.products WHERE deleted_at IS NULL AND parent_id IS NULL`)
      ).rows as Row[];
      const accounts = (b.pay_accounts as Record<string, unknown> | null) ?? {};
      const published = Number(p.published);
      // Ce qui manque pour une boutique complète, dans l'ordre où le faire
      const checklist = [
        {
          key: 'products',
          label: 'Mettre des produits en ligne',
          done: published >= 3,
          hint: `${published} en ligne (3 au moins)`,
        },
        {
          key: 'photos',
          label: 'Une photo pour chaque produit',
          done: published > 0 && Number(p.no_photo) === 0,
          hint: Number(p.no_photo) ? `${p.no_photo} produit(s) sans photo` : null,
        },
        { key: 'logo', label: 'Ajouter le logo', done: !!b.logo_file_id, hint: null },
        { key: 'cover', label: 'Photo de couverture', done: !!settings.coverFileId, hint: null },
        { key: 'tagline', label: 'Phrase d’accroche', done: !!settings.tagline, hint: null },
        { key: 'whatsapp', label: 'Numéro WhatsApp', done: !!settings.whatsapp, hint: null },
        {
          key: 'delivery',
          label: 'Livraison ou retrait',
          done: settings.pickup || (settings.delivery && (settings.zones.length > 0 || !!settings.deliveryZone)),
          hint: null,
        },
        {
          key: 'payment',
          label: 'Paiement mobile (Wave, Orange Money…)',
          done: settings.payMethods.some((m) => m !== 'cash' && !!accounts[m]),
          hint: null,
        },
        { key: 'hours', label: 'Horaires d’ouverture', done: !!settings.hours, hint: null },
        { key: 'policy', label: 'Conditions (retours, échanges)', done: !!settings.policy, hint: null },
      ];
      return {
        slug: b.slug,
        path: `/s/${b.slug}`,
        settings,
        checklist,
        score: Math.round((checklist.filter((c) => c.done).length / checklist.length) * 100),
        stats: {
          newOrders: Number(stats.new_orders),
          openOrders: Number(stats.open_orders),
          monthOrders: Number(stats.month_orders),
          monthRevenue: Number(stats.month_revenue),
          publishedProducts: published,
          featuredProducts: Number(p.featured),
          totalProducts: Number(p.total),
        },
      };
    });
  }

  saveSettings(businessId: string, input: SettingsInput) {
    return this.dbs.withTenant(businessId, async (tx) => {
      const current = await this.settingsRow(tx);
      const next: ShopSettings = {
        ...current,
        ...(Object.fromEntries(Object.entries(input).filter(([, v]) => v !== undefined)) as Partial<typeof current>),
      };
      if (input.whatsapp !== undefined && input.whatsapp !== null && input.whatsapp !== '') {
        const p = normalizePhone(input.whatsapp, await tenantCountry(tx, businessId));
        if (!p) throw new AppError('PHONE_INVALID', 'Numéro WhatsApp invalide', 422);
        next.whatsapp = p;
      } else if (input.whatsapp === '') {
        next.whatsapp = null;
      }
      // Textes vides : effacés
      for (const k of [
        'title',
        'tagline',
        'description',
        'deliveryZone',
        'deliveryDelay',
        'pauseMessage',
        'policy',
        'announcement',
      ] as const) {
        if (next[k] === '') next[k] = null;
      }
      // Zones : noms uniques, sans vide ; réseaux : liens ou identifiants nettoyés
      const seen = new Set<string>();
      next.zones = next.zones
        .map((z) => ({ name: z.name.trim(), fee: Math.max(0, Math.round(z.fee)) }))
        .filter((z) => z.name && !seen.has(z.name.toLowerCase()) && seen.add(z.name.toLowerCase()));
      next.socials = Object.fromEntries(
        Object.entries(next.socials ?? {})
          .map(([k, v]) => [k, (v ?? '').trim().replace(/^@/, '')])
          .filter(([, v]) => v),
      );
      if (!next.payMethods.length) next.payMethods = ['cash'];
      if (next.hours) {
        for (const d of DAYS) {
          const h = next.hours[d];
          if (h && !(/^\d{2}:\d{2}$/.test(h.open) && /^\d{2}:\d{2}$/.test(h.close) && h.open !== h.close)) {
            throw new AppError('VALIDATION_FAILED', 'Horaires invalides (ex. 08:00 – 20:00)', 422);
          }
        }
      }
      if (!next.pickup && !next.delivery) {
        throw new AppError('VALIDATION_FAILED', 'Proposez au moins le retrait en boutique ou la livraison', 422);
      }
      await tx.execute(sql`
        INSERT INTO shop.settings
          (business_id, enabled, title, tagline, description, whatsapp, pickup, delivery, delivery_fee, delivery_zone, min_order,
           zones, free_delivery_from, delivery_delay, hours, paused, pause_message, pay_methods, policy, socials,
           announcement, hide_out_of_stock, updated_at)
        VALUES (${businessId}, ${next.enabled}, ${next.title}, ${next.tagline}, ${next.description}, ${next.whatsapp}, ${next.pickup},
                ${next.delivery}, ${next.deliveryFee}, ${next.deliveryZone}, ${next.minOrder},
                ${JSON.stringify(next.zones)}::jsonb, ${next.freeDeliveryFrom}, ${next.deliveryDelay},
                ${next.hours ? JSON.stringify(next.hours) : null}::jsonb, ${next.paused}, ${next.pauseMessage},
                ${JSON.stringify(next.payMethods)}::jsonb, ${next.policy}, ${JSON.stringify(next.socials)}::jsonb,
                ${next.announcement}, ${next.hideOutOfStock}, now())
        ON CONFLICT (business_id) DO UPDATE SET
          enabled = EXCLUDED.enabled, title = EXCLUDED.title, tagline = EXCLUDED.tagline, description = EXCLUDED.description,
          whatsapp = EXCLUDED.whatsapp, pickup = EXCLUDED.pickup, delivery = EXCLUDED.delivery,
          delivery_fee = EXCLUDED.delivery_fee, delivery_zone = EXCLUDED.delivery_zone,
          min_order = EXCLUDED.min_order, zones = EXCLUDED.zones, free_delivery_from = EXCLUDED.free_delivery_from,
          delivery_delay = EXCLUDED.delivery_delay, hours = EXCLUDED.hours, paused = EXCLUDED.paused,
          pause_message = EXCLUDED.pause_message, pay_methods = EXCLUDED.pay_methods, policy = EXCLUDED.policy,
          socials = EXCLUDED.socials, announcement = EXCLUDED.announcement,
          hide_out_of_stock = EXCLUDED.hide_out_of_stock, updated_at = now()`);
      return this.settingsRow(tx);
    });
  }

  /**
   * Adresse de la boutique (…/s/mon-adresse), partagée avec la réservation. Les anciens liens
   * partagés ne marchent plus : l'app prévient avant.
   */
  async setAddress(businessId: string, raw: string) {
    const slug = raw
      .trim()
      .toLowerCase()
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
      .replace(/[^a-z0-9]+/g, '-')
      .replace(/^-+|-+$/g, '');
    if (slug.length < 3 || slug.length > 60 || RESERVED.has(slug)) {
      throw new AppError('VALIDATION_FAILED', 'Adresse : 3 à 60 lettres ou chiffres (ex. awa-beaute)', 422);
    }
    return this.dbs.transaction(async (tx) => {
      // Prise par une autre boutique, maintenant ou avant (ses anciens liens restent à elle)
      const taken = await tx.execute(sql`
        SELECT 1 FROM core.businesses WHERE slug = ${slug} AND id <> ${businessId}
        UNION ALL SELECT 1 FROM core.business_old_slugs WHERE slug = ${slug} AND business_id <> ${businessId}`);
      if (taken.rows.length) throw AppError.conflict(msg('L’adresse « {0} » est déjà prise', [slug]));
      const [cur] = (await tx.execute(sql`SELECT slug FROM core.businesses WHERE id = ${businessId}`)).rows as Row[];
      if (cur.slug === slug) return { slug, path: `/s/${slug}` };
      // L'ancienne adresse reste valable (QR codes imprimés, liens partagés) et réservée
      await tx.execute(sql`
        INSERT INTO core.business_old_slugs (slug, business_id) VALUES (${cur.slug as string}, ${businessId})
        ON CONFLICT (slug) DO NOTHING`);
      await tx.execute(sql`DELETE FROM core.business_old_slugs WHERE slug = ${slug} AND business_id = ${businessId}`);
      await tx.execute(sql`UPDATE core.businesses SET slug = ${slug}, updated_at = now() WHERE id = ${businessId}`);
      return { slug, path: `/s/${slug}` };
    });
  }

  /** Aperçu du lien partagé (WhatsApp, Facebook) : nom, accroche, image. Null si la boutique est fermée. */
  async meta(slug: string): Promise<{ title: string; description: string; imageFileId: string | null } | null> {
    try {
      const b = await this.resolve(slug);
      return await this.dbs.withTenant(b.id, async (tx) => {
        const st = await this.settingsRow(tx);
        if (!st.enabled) return null;
        const name = st.title || b.name;
        return {
          title: st.tagline ? `${name} · ${st.tagline}` : `${name} · boutique en ligne`,
          description:
            st.description ||
            [
              st.delivery ? 'Livraison' : null,
              st.pickup ? 'retrait en boutique' : null,
              'commande en 1 minute, sans compte',
            ]
              .filter(Boolean)
              .join(', '),
          imageFileId: st.coverFileId ?? b.logoFileId,
        };
      });
    } catch {
      return null;
    }
  }

  /** Image de couverture de la vitrine (remplace l'ancienne). */
  setCover(businessId: string, userId: string, data: Buffer) {
    return this.dbs.withTenant(businessId, async (tx) => {
      const [before] = (await tx.execute(sql`SELECT cover_file_id FROM shop.settings`)).rows as Row[];
      const saved = await this.files.saveImage(tx, { businessId, kind: 'shop-cover', data, createdBy: userId });
      await tx.execute(sql`
        INSERT INTO shop.settings (business_id, cover_file_id, updated_at) VALUES (${businessId}, ${saved.id}, now())
        ON CONFLICT (business_id) DO UPDATE SET cover_file_id = EXCLUDED.cover_file_id, updated_at = now()`);
      if (before?.cover_file_id) await this.files.remove(tx, before.cover_file_id as string);
      return this.settingsRow(tx);
    });
  }

  removeCover(businessId: string) {
    return this.dbs.withTenant(businessId, async (tx) => {
      const [before] = (await tx.execute(sql`SELECT cover_file_id FROM shop.settings`)).rows as Row[];
      if (before?.cover_file_id) {
        await tx.execute(sql`UPDATE shop.settings SET cover_file_id = NULL, updated_at = now()`);
        await this.files.remove(tx, before.cover_file_id as string);
      }
      return this.settingsRow(tx);
    });
  }

  /** Publie ou retire des produits de la boutique (tous si [productIds] est absent). */
  publish(businessId: string, input: { productIds?: string[]; published: boolean }) {
    return this.dbs.withTenant(businessId, async (tx) => {
      const ids = input.productIds;
      const res = await tx.execute(sql`
        UPDATE catalog.products SET published = ${input.published}, updated_at = now(), version = version + 1
        WHERE deleted_at IS NULL AND published <> ${input.published}
          ${
            ids
              ? sql`AND (id IN (${sql.join(
                  ids.map((i) => sql`${i}`),
                  sql`, `,
                )}) OR parent_id IN (${sql.join(
                  ids.map((i) => sql`${i}`),
                  sql`, `,
                )}))`
              : sql``
          }
        RETURNING id, parent_id`);
      // Les variantes suivent leur modèle : on compte les produits, pas chaque taille
      return { updated: (res.rows as Row[]).filter((r) => !r.parent_id).length };
    });
  }

  orders(businessId: string, q: { filter: 'new' | 'open' | 'done' | 'all'; limit: number; offset: number }) {
    return this.dbs.withTenant(businessId, async (tx) => {
      const filter =
        q.filter === 'new'
          ? sql`WHERE status = 'new'`
          : q.filter === 'open'
            ? sql`WHERE status IN ('new', 'confirmed', 'ready', 'delivering')`
            : q.filter === 'done'
              ? sql`WHERE status IN ('completed', 'cancelled')`
              : sql``;
      const rows = (
        await tx.execute(sql`
          SELECT o.*, (SELECT count(*)::int FROM shop.order_lines l WHERE l.order_id = o.id) AS line_count
          FROM shop.orders o ${filter}
          ORDER BY o.created_at DESC, o.id DESC LIMIT ${q.limit + 1} OFFSET ${q.offset}`)
      ).rows as Row[];
      return {
        data: rows.slice(0, q.limit).map((r) => this.summary(r)),
        nextOffset: rows.length > q.limit ? q.offset + q.limit : null,
      };
    });
  }

  order(businessId: string, id: string) {
    return this.dbs.withTenant(businessId, async (tx) => {
      const o = await this.findOrder(tx, id);
      if (!o) throw AppError.notFound('Commande');
      return o;
    });
  }

  /**
   * Fait avancer une commande. « completed » enregistre la vente (stock, caisse, crédit
   * éventuel) avec l'identifiant de la commande : un renvoi ne crée pas deux ventes.
   */
  async setStatus(
    businessId: string,
    userId: string,
    id: string,
    input: { status: ShopOrderStatus; reason?: string | null; payment?: { method: PayMethod; amount: number } | null },
  ) {
    const before = await this.order(businessId, id);
    const from = before.status as ShopOrderStatus;
    if (from === input.status) return before;
    if (!canMove(from, input.status, before.mode as 'pickup' | 'delivery')) {
      throw new AppError(
        'DOCUMENT_LOCKED',
        msg('Une commande « {0} » ne peut pas passer à « {1} »', [
          STATUS_LABELS[from].toLowerCase(),
          STATUS_LABELS[input.status].toLowerCase(),
        ]),
        409,
      );
    }

    let saleId: string | null = null;
    if (input.status === 'completed') {
      const paid = input.payment?.amount ?? before.total;
      if (paid > before.total) {
        throw new AppError('OVERPAYMENT', 'Le montant payé dépasse le total de la commande', 422);
      }
      const items = before.lines.map((l) => ({ productId: l.productId, quantity: l.quantity, unitPrice: l.unitPrice }));
      const extra = before.deliveryFee > 0 ? [{ name: 'Livraison', quantity: 1, unitPrice: before.deliveryFee }] : [];
      const { sale } = await this.sales.create(
        businessId,
        userId,
        {
          id,
          customerId: before.contactId,
          items: [...items, ...extra],
          payments: paid > 0 ? [{ method: input.payment?.method ?? 'cash', amount: paid }] : [],
          note: `Commande en ligne ${before.number}`,
        },
        // Le stock a été vérifié quand le client a commandé : la livraison ne doit pas être bloquée
        { skipStockCheck: true },
      );
      saleId = sale.id;
    }

    return this.dbs.withTenant(businessId, async (tx) => {
      const [locked] = (await tx.execute(sql`SELECT status FROM shop.orders WHERE id = ${id} FOR UPDATE`)).rows as {
        status: ShopOrderStatus;
      }[];
      if (locked.status !== from) {
        throw new AppError('CONFLICT', 'La commande vient d’être modifiée : actualisez', 409);
      }
      await tx.execute(sql`
        UPDATE shop.orders SET status = ${input.status}, updated_at = now(),
          confirmed_at = CASE WHEN ${input.status} = 'confirmed' THEN now() ELSE confirmed_at END,
          completed_at = CASE WHEN ${input.status} = 'completed' THEN now() ELSE completed_at END,
          cancelled_at = CASE WHEN ${input.status} = 'cancelled' THEN now() ELSE cancelled_at END,
          cancel_reason = CASE WHEN ${input.status} = 'cancelled' THEN ${input.reason ?? null} ELSE cancel_reason END,
          sale_id = coalesce(${saleId}::uuid, sale_id)
        WHERE id = ${id}`);
      await this.outbox.record(tx, {
        type: 'shop.order_status_changed',
        businessId,
        aggregateId: id,
        actorId: userId,
        payload: { orderId: id, number: before.number, from, to: input.status, saleId },
      });
      return (await this.findOrder(tx, id))!;
    });
  }

  // ------------------------------------------------------------------ interne

  /** Réglages de la boutique ; fermée si le module « shop » n'est pas activé pour l'entreprise. */
  private async settingsRow(tx: Tx): Promise<ShopSettings> {
    const [s] = (
      await tx.execute(sql`
        SELECT st.*, EXISTS (SELECT 1 FROM core.module_activations m WHERE m.module = 'shop' AND m.enabled) AS module_on
        FROM (SELECT 1) one LEFT JOIN shop.settings st ON true LIMIT 1`)
    ).rows as Row[];
    const moduleOn = s?.module_on as boolean;
    if (s && s.business_id === null) {
      return {
        enabled: false,
        title: null,
        tagline: null,
        coverFileId: null,
        description: null,
        whatsapp: null,
        pickup: true,
        delivery: true,
        deliveryFee: 0,
        deliveryZone: null,
        minOrder: 0,
        ...EXTRA_DEFAULTS,
      };
    }
    return {
      enabled: s ? (s.enabled as boolean) && moduleOn : false,
      title: (s?.title as string) ?? null,
      tagline: (s?.tagline as string) ?? null,
      coverFileId: (s?.cover_file_id as string) ?? null,
      description: (s?.description as string) ?? null,
      whatsapp: (s?.whatsapp as string) ?? null,
      pickup: s ? (s.pickup as boolean) : true,
      delivery: s ? (s.delivery as boolean) : true,
      deliveryFee: s ? Number(s.delivery_fee) : 0,
      deliveryZone: (s?.delivery_zone as string) ?? null,
      minOrder: s ? Number(s.min_order) : 0,
      ...(s
        ? {
            zones: ((s.zones as Zone[] | null) ?? []).map((z) => ({ name: z.name, fee: Number(z.fee) })),
            freeDeliveryFrom: s.free_delivery_from == null ? null : Number(s.free_delivery_from),
            deliveryDelay: (s.delivery_delay as string) ?? null,
            hours: (s.hours as Hours | null) ?? null,
            paused: s.paused === true,
            pauseMessage: (s.pause_message as string) ?? null,
            payMethods: ((s.pay_methods as ShopPay[] | null) ?? ['cash']).filter((m) => SHOP_PAY.includes(m)),
            policy: (s.policy as string) ?? null,
            socials: (s.socials as Socials | null) ?? {},
            announcement: (s.announcement as string) ?? null,
            hideOutOfStock: s.hide_out_of_stock === true,
          }
        : EXTRA_DEFAULTS),
    };
  }

  /** Client de l'annuaire retrouvé par son téléphone, ou créé. */
  private async contactFor(tx: Tx, businessId: string, name: string, phone: string): Promise<string> {
    const [c] = (
      await tx.execute(sql`
        SELECT id, type FROM contacts.contacts WHERE phone = ${phone} AND deleted_at IS NULL
        ORDER BY (type = 'customer') DESC, created_at LIMIT 1`)
    ).rows as { id: string; type: string }[];
    if (c) {
      if (c.type === 'supplier') {
        await tx.execute(sql`UPDATE contacts.contacts SET type = 'both', updated_at = now() WHERE id = ${c.id}`);
      }
      return c.id;
    }
    const id = newId();
    await tx.execute(sql`
      INSERT INTO contacts.contacts (id, business_id, type, name, phone, notes)
      VALUES (${id}, ${businessId}, 'customer', ${name}, ${phone}, 'Client de la boutique en ligne')`);
    await this.outbox.record(tx, {
      type: 'contact.created',
      businessId,
      aggregateId: id,
      actorId: null,
      payload: { contactId: id, type: 'customer', name, phone },
    });
    return id;
  }

  private async nextNumber(tx: Tx, businessId: string): Promise<string> {
    const y = year();
    const res = await tx.execute(sql`
      INSERT INTO shop.sequences (business_id, key, year, last_value) VALUES (${businessId}, 'order', ${y}, 1)
      ON CONFLICT (business_id, key, year) DO UPDATE SET last_value = shop.sequences.last_value + 1
      RETURNING last_value`);
    const n = (res.rows[0] as { last_value: number }).last_value;
    return `CMD-${y}-${String(n).padStart(4, '0')}`;
  }

  private summary(r: Row) {
    return {
      id: r.id as string,
      number: r.number as string,
      status: r.status as ShopOrderStatus,
      customerName: r.customer_name as string,
      customerPhone: r.customer_phone as string,
      mode: r.mode as 'pickup' | 'delivery',
      total: Number(r.total),
      lineCount: Number(r.line_count ?? 0),
      createdAt: r.created_at as Date,
    };
  }

  private async findOrder(tx: Tx, id: string) {
    const [o] = (await tx.execute(sql`SELECT * FROM shop.orders WHERE id = ${id}`)).rows as Row[];
    if (!o) return null;
    const lines = (
      await tx.execute(sql`
        SELECT l.id, l.product_id, l.name, l.quantity, l.unit_price, l.total,
               coalesce(p.image_file_ids[1], (SELECT pp.image_file_ids[1] FROM catalog.products pp WHERE pp.id = p.parent_id))
                 AS image_file_id, p.unit
        FROM shop.order_lines l LEFT JOIN catalog.products p ON p.id = l.product_id
        WHERE l.order_id = ${id} ORDER BY l.position`)
    ).rows as Row[];
    return {
      ...this.summary({ ...o, line_count: lines.length }),
      contactId: (o.contact_id as string) ?? null,
      address: (o.address as string) ?? null,
      note: (o.note as string) ?? null,
      zone: (o.zone as string) ?? null,
      payMethod: (o.pay_method as ShopPay) ?? null,
      subtotal: Number(o.subtotal),
      deliveryFee: Number(o.delivery_fee),
      saleId: (o.sale_id as string) ?? null,
      confirmedAt: (o.confirmed_at as Date) ?? null,
      completedAt: (o.completed_at as Date) ?? null,
      cancelledAt: (o.cancelled_at as Date) ?? null,
      cancelReason: (o.cancel_reason as string) ?? null,
      lines: lines.map((l) => ({
        id: l.id as string,
        productId: l.product_id as string,
        name: l.name as string,
        unit: (l.unit as string) ?? 'pièce',
        quantity: Number(l.quantity),
        unitPrice: Number(l.unit_price),
        total: Number(l.total),
        imageFileId: (l.image_file_id as string) ?? null,
      })),
    };
  }

  /** Ce que le client voit de sa commande (pas de lien vers l'annuaire ni la vente). */
  private publicView(o: NonNullable<Awaited<ReturnType<ShopService['findOrder']>>>) {
    return {
      id: o.id,
      number: o.number,
      status: o.status,
      statusLabel: STATUS_LABELS[o.status],
      customerName: o.customerName,
      mode: o.mode,
      address: o.address,
      zone: o.zone,
      payMethod: o.payMethod,
      payLabel: o.payMethod ? PAY_LABEL[o.payMethod] : null,
      subtotal: o.subtotal,
      deliveryFee: o.deliveryFee,
      total: o.total,
      createdAt: o.createdAt,
      lines: o.lines.map((l) => ({ name: l.name, quantity: l.quantity, unitPrice: l.unitPrice, total: l.total })),
    };
  }
}
