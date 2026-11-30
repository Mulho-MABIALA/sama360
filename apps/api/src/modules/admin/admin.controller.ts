import { Body, Controller, Get, HttpCode, Param, ParseUUIDPipe, Post, Query } from '@nestjs/common';
import { z } from 'zod';
import type { AuthUser } from '../../shared/auth/auth.types';
import { CurrentUser } from '../../shared/auth/decorators';
import { parse } from '../../shared/http/zod';
import { AdminOpsService } from './admin-ops.service';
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

const Suspend = z.object({ reason: z.string().trim().min(3).max(300) });

/** Back office de l'équipe XIM (numéros dans ADMIN_PHONES). */
@Controller('v1/admin')
export class AdminController {
  constructor(
    private readonly admin: AdminService,
    private readonly feedback: FeedbackService,
    private readonly ops: AdminOpsService,
  ) {}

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
