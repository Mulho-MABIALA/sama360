import { Module } from '@nestjs/common';
import { CoreModule } from '../core/core.module';
import { InventoryModule } from '../inventory/inventory.module';
import { SalesModule } from '../sales/sales.module';
import { DemoService } from './demo.service';

/** Boutique de démonstration du compte de validation (REVIEW_PHONE). */
@Module({
  imports: [CoreModule, InventoryModule, SalesModule],
  providers: [DemoService],
  exports: [DemoService],
})
export class DemoModule {}
