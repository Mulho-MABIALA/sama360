import { Module } from '@nestjs/common';
import { CatalogController } from './catalog.controller';
import { CatalogEventHandlers } from './catalog.events';
import { InventoryModule } from '../inventory/inventory.module';

@Module({
  imports: [InventoryModule],
  controllers: [CatalogController],
  providers: [CatalogEventHandlers],
})
export class CatalogModule {}
