import {
  Body,
  Controller,
  Delete,
  Get,
  HttpCode,
  Param,
  ParseUUIDPipe,
  Post,
  Query,
  Res,
  StreamableFile,
} from '@nestjs/common';
import type { Response } from 'express';
import { z } from 'zod';
import type { AuthUser } from '../../shared/auth/auth.types';
import { CurrentUser } from '../../shared/auth/decorators';
import { AppError } from '../../shared/http/app-error';
import { parse } from '../../shared/http/zod';
import { AdminGrowthService } from './admin-growth.service';
import { AdminOpsService } from './admin-ops.service';
import { AdminPlusService, EXPENSE_CATEGORIES } from './admin-plus.service';
import { AdminService } from './admin.service';
import { FeedbackService } from './feedback.service';

const ListQuery = z.object({
  q: z.string().trim().max(80).optional(),
  country: z.enum(['SN', 'CI', 'CG']).optional(),
  plan: z.enum(['trial', 'active', 'expired', 'free']).optional(),
  status: z.enum(['active', 'suspended', 'deleted']).optional(),
  sort: z.enum(['recent', 'name', 'activity', 'revenue']).optional(),
  page: z.coerce.number().int().min(1).max(10_000).optional(),
  pageSize: z.coerce.number().int().min(1).max(100).optional(),
});

const PaymentsQuery = z.object({
  source: z.enum(['online', 'manual']).optional(),
  status: z.enum(['paid', 'pending', 'to_check', 'rejected', 'failed']).optional(),
  page: z.coerce.number().int().min(1).max(10_000).optional(),
  pageSize: z.coerce.number().int().min(1).max(100).optional(),
});

const Gift = z.object({
  days: z.number().int().min(1).max(366),
  reason: z.string().trim().max(200).nullish(),
});
const ActivityQuery = z.object({
  kind: z.enum(['shop', 'user', 'payment', 'team', 'feedback', 'closed']).optional(),
  before: z.string().datetime().optional(),
  limit: z.coerce.number().int().min(1).max(100).optional(),
});
const UsersQuery = z.object({
  q: z.string().trim().max(80).optional(),
  status: z.enum(['active', 'suspended']).optional(),
  page: z.coerce.number().int().min(1).max(10_000).optional(),
});

const Announce = z.object({
  title: z.string().trim().min(3).max(120),
  body: z.string().trim().min(3).max(400),
  country: z.enum(['SN', 'CI', 'CG']).nullish(),
  plan: z.enum(['trial', 'active', 'expired', 'free']).nullish(),
  category: z.string().trim().max(40).nullish(),
  inactiveDays: z.number().int().min(1).max(365).nullish(),
});
const Audience = Announce.omit({ title: true, body: true });
const OtpQuery = z.object({
  days: z.coerce
    .number()
    .int()
    .refine((d) => [7, 30, 90].includes(d))
    .optional(),
});
const Block = z.object({ prefix: z.string().trim().min(4).max(16), reason: z.string().trim().min(2).max(200) });
const Agent = z.object({
  name: z.string().trim().min(2).max(80),
  phone: z.string().trim().max(20).nullish(),
  zone: z.string().trim().max(80).nullish(),
  code: z.string().trim().max(12).nullish(),
  perActive: z.number().int().min(0).max(1_000_000),
  perPro: z.number().int().min(0).max(1_000_000),
});
const Active = z.object({ active: z.boolean() });
const Payout = z.object({
  amount: z.number().int().positive().max(100_000_000),
  note: z.string().trim().max(200).nullish(),
});
const Promo = z
  .object({
    code: z.string().trim().min(3).max(20),
    label: z.string().trim().min(2).max(120),
    kind: z.enum(['days', 'discount']),
    days: z.number().int().min(1).max(365).nullish(),
    percent: z.number().int().min(1).max(90).nullish(),
    maxUses: z.number().int().min(1).max(1_000_000).nullish(),
    endsAt: z.string().datetime({ offset: true }).nullish(),
  })
  .refine((p) => (p.kind === 'days' ? !!p.days : !!p.percent), {
    message: 'Indiquez le nombre de jours offerts ou le pourcentage de remise',
  });
const OrdersQuery = z.object({
  status: z.enum(['new', 'confirmed', 'ready', 'delivering', 'completed', 'cancelled']).optional(),
  days: z.coerce
    .number()
    .int()
    .refine((d) => [7, 30, 90].includes(d))
    .optional(),
});
const AddAdmin = z.object({ phone: z.string().trim().min(6).max(20) });
const Expense = z.object({
  label: z.string().trim().min(2).max(120),
  category: z.enum(EXPENSE_CATEGORIES),
  amount: z.number().int().positive().max(1_000_000_000),
  spentOn: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
  note: z.string().trim().max(300).nullish(),
});

const Suspend = z.object({ reason: z.string().trim().min(3).max(300) });

/** Back office de l'équipe XIM (numéros dans ADMIN_PHONES). */
@Controller('v1/admin')
export class AdminController {
  constructor(
    private readonly admin: AdminService,
    private readonly feedback: FeedbackService,
    private readonly ops: AdminOpsService,
    private readonly plus: AdminPlusService,
    private readonly growth: AdminGrowthService,
  ) {}

  // ───── codes de connexion : coût et fraude
  @Get('otp')
  async otp(@CurrentUser() user: AuthUser, @Query() query: unknown) {
    await this.admin.assertAdmin(user.id);
    return this.growth.otp(parse(OtpQuery, query).days);
  }

  @Post('otp/blocks')
  async block(@CurrentUser() user: AuthUser, @Body() body: unknown) {
    await this.admin.assertAdmin(user.id);
    const b = parse(Block, body);
    return this.growth.block(user.id, b.prefix, b.reason);
  }

  @Delete('otp/blocks/:prefix')
  async unblock(@CurrentUser() user: AuthUser, @Param('prefix') prefix: string) {
    await this.admin.assertAdmin(user.id);
    return this.growth.unblock(prefix);
  }

  // ───── commerciaux de terrain
  @Get('agents')
  async agents(@CurrentUser() user: AuthUser) {
    await this.admin.assertAdmin(user.id);
    return { items: await this.growth.agents() };
  }

  @Post('agents')
  async addAgent(@CurrentUser() user: AuthUser, @Body() body: unknown) {
    await this.admin.assertAdmin(user.id);
    return this.growth.saveAgent(user.id, parse(Agent, body));
  }

  @Post('agents/:id')
  @HttpCode(200)
  async editAgent(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() body: unknown) {
    await this.admin.assertAdmin(user.id);
    return this.growth.saveAgent(user.id, parse(Agent, body), id);
  }

  @Post('agents/:id/active')
  @HttpCode(200)
  async agentActive(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() body: unknown) {
    await this.admin.assertAdmin(user.id);
    return this.growth.setAgentActive(id, parse(Active, body).active);
  }

  @Post('agents/:id/payouts')
  async payAgent(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() body: unknown) {
    await this.admin.assertAdmin(user.id);
    const p = parse(Payout, body);
    return this.growth.payAgent(user.id, id, p.amount, p.note);
  }

  // ───── codes promo
  @Get('promos')
  async promos(@CurrentUser() user: AuthUser) {
    await this.admin.assertAdmin(user.id);
    return { items: await this.growth.promos() };
  }

  @Post('promos')
  async addPromo(@CurrentUser() user: AuthUser, @Body() body: unknown) {
    await this.admin.assertAdmin(user.id);
    return this.growth.savePromo(user.id, parse(Promo, body));
  }

  @Post('promos/:code/active')
  @HttpCode(200)
  async promoActive(@CurrentUser() user: AuthUser, @Param('code') code: string, @Body() body: unknown) {
    await this.admin.assertAdmin(user.id);
    return this.growth.setPromoActive(code.toUpperCase(), parse(Active, body).active);
  }

  // ───── vue support (lecture seule, avec l'accord du commerçant)
  @Post('businesses/:id/support-view')
  async supportView(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    await this.admin.assertAdmin(user.id);
    return this.growth.supportView(user.id, id);
  }

  // ───── annonces : combien de boutiques seront touchées
  @Post('announcements/audience')
  @HttpCode(200)
  async audience(@CurrentUser() user: AuthUser, @Body() body: unknown) {
    await this.admin.assertAdmin(user.id);
    return { count: (await this.plus.audience(parse(Audience, body))).length };
  }

  // ───── annonces
  @Get('announcements')
  async announcements(@CurrentUser() user: AuthUser) {
    await this.admin.assertAdmin(user.id);
    return this.plus.announcements();
  }

  @Post('announcements')
  async announce(@CurrentUser() user: AuthUser, @Body() body: unknown) {
    await this.admin.assertAdmin(user.id);
    return this.plus.announce(user.id, parse(Announce, body));
  }

  // ───── commandes en ligne de toutes les boutiques
  @Get('orders')
  async orders(@CurrentUser() user: AuthUser, @Query() query: unknown) {
    await this.admin.assertAdmin(user.id);
    return this.plus.orders(parse(OrdersQuery, query));
  }

  // ───── équipe XIM
  @Get('team')
  async team(@CurrentUser() user: AuthUser) {
    await this.admin.assertAdmin(user.id);
    return this.plus.team();
  }

  @Post('team')
  async addAdmin(@CurrentUser() user: AuthUser, @Body() body: unknown) {
    await this.admin.assertAdmin(user.id);
    return this.plus.addAdmin(user.id, parse(AddAdmin, body).phone);
  }

  @Delete('team/:userId')
  async removeAdmin(@CurrentUser() user: AuthUser, @Param('userId', ParseUUIDPipe) id: string) {
    await this.admin.assertAdmin(user.id);
    return this.plus.removeAdmin(user.id, id);
  }

  // ───── exports Excel (CSV « ; »)
  @Get('export/:kind')
  async export(@CurrentUser() user: AuthUser, @Param('kind') kind: string, @Res({ passthrough: true }) res: Response) {
    await this.admin.assertAdmin(user.id);
    if (!['businesses', 'payments', 'users'].includes(kind)) throw AppError.notFound('Export');
    const csv = await this.plus.export(kind as 'businesses' | 'payments' | 'users');
    const name = { businesses: 'commercants', payments: 'paiements', users: 'comptes' }[kind];
    res.setHeader('Content-Type', 'text/csv; charset=utf-8');
    res.setHeader(
      'Content-Disposition',
      `attachment; filename="xim-${name}-${new Date().toISOString().slice(0, 10)}.csv"`,
    );
    return new StreamableFile(Buffer.from(csv, 'utf8'));
  }

  // ───── finances de la plateforme
  @Get('finances')
  async finances(@CurrentUser() user: AuthUser) {
    await this.admin.assertAdmin(user.id);
    return this.plus.finances();
  }

  @Get('expenses')
  async expenses(@CurrentUser() user: AuthUser, @Query('month') month?: string) {
    await this.admin.assertAdmin(user.id);
    return this.plus.expenses(month && /^\d{4}-\d{2}$/.test(month) ? month : undefined);
  }

  @Post('expenses')
  async addExpense(@CurrentUser() user: AuthUser, @Body() body: unknown) {
    await this.admin.assertAdmin(user.id);
    return this.plus.addExpense(user.id, parse(Expense, body));
  }

  @Delete('expenses/:id')
  async deleteExpense(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    await this.admin.assertAdmin(user.id);
    return this.plus.deleteExpense(id);
  }

  /** Fil d'activité de toute la plateforme (inscriptions, paiements, gestes de l'équipe, retours). */
  @Get('activity')
  async activity(@CurrentUser() user: AuthUser, @Query() query: unknown) {
    await this.admin.assertAdmin(user.id);
    return this.ops.activity(parse(ActivityQuery, query));
  }

  @Get('users')
  async users(@CurrentUser() user: AuthUser, @Query() query: unknown) {
    await this.admin.assertAdmin(user.id);
    return this.ops.users(parse(UsersQuery, query));
  }

  @Post('users/:id/suspend')
  @HttpCode(200)
  async suspendUser(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() body: unknown) {
    await this.admin.assertAdmin(user.id);
    return this.ops.setUserSuspended(user.id, id, true, parse(Suspend, body).reason);
  }

  @Post('users/:id/unsuspend')
  @HttpCode(200)
  async unsuspendUser(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    await this.admin.assertAdmin(user.id);
    return this.ops.setUserSuspended(user.id, id, false);
  }

  /** Santé technique : base, Redis, codes SMS, sessions, files d'attente. */
  @Get('system')
  async system(@CurrentUser() user: AuthUser) {
    await this.admin.assertAdmin(user.id);
    return this.ops.system();
  }

  @Get('overview')
  async overview(@CurrentUser() user: AuthUser, @Query('days') days?: string) {
    await this.admin.assertAdmin(user.id);
    const d = [7, 30, 90, 365].includes(Number(days)) ? Number(days) : 30;
    return { ...(await this.admin.overview(d)), newFeedback: await this.feedback.newCount() };
  }

  @Get('businesses')
  async businesses(@CurrentUser() user: AuthUser, @Query() query: unknown) {
    await this.admin.assertAdmin(user.id);
    const q = parse(ListQuery, query);
    return this.admin.listBusinesses({ ...q, search: q.q });
  }

  @Get('businesses/:id')
  async business(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    await this.admin.assertAdmin(user.id);
    return this.admin.business(id);
  }

  @Post('businesses/:id/gift')
  @HttpCode(200)
  async gift(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() body: unknown) {
    await this.admin.assertAdmin(user.id);
    const b = parse(Gift, body);
    return this.admin.gift(user.id, id, b.days, b.reason || null);
  }

  @Post('businesses/:id/suspend')
  @HttpCode(200)
  async suspend(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() body: unknown) {
    await this.admin.assertAdmin(user.id);
    return this.admin.suspend(user.id, id, parse(Suspend, body).reason);
  }

  @Post('businesses/:id/unsuspend')
  @HttpCode(200)
  async unsuspend(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    await this.admin.assertAdmin(user.id);
    return this.admin.unsuspend(user.id, id);
  }

  @Post('businesses/:id/restore')
  @HttpCode(200)
  async restore(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string) {
    await this.admin.assertAdmin(user.id);
    return this.admin.restore(user.id, id);
  }

  @Get('payments')
  async payments(@CurrentUser() user: AuthUser, @Query() query: unknown) {
    await this.admin.assertAdmin(user.id);
    return this.admin.payments(parse(PaymentsQuery, query));
  }
}
