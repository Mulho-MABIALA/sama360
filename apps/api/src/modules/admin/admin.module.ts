import { Module } from '@nestjs/common';
import { BillingModule } from '../billing/billing.module';
import { CoreModule } from '../core/core.module';
import { AdminController } from './admin.controller';
import { NotificationsModule } from '../notifications/notifications.module';
import { AdminOpsService } from './admin-ops.service';
import { AdminPlusService } from './admin-plus.service';
import { AdminService } from './admin.service';
import { FeedbackController } from './feedback.controller';
import { FeedbackService } from './feedback.service';

@Module({
  imports: [BillingModule, CoreModule, NotificationsModule],
  controllers: [AdminController, FeedbackController],
  providers: [AdminService, AdminOpsService, AdminPlusService, FeedbackService],
})
export class AdminModule {}
