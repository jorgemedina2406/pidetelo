import { Module, NestModule, MiddlewareConsumer } from '@nestjs/common';
import { ConfigModule } from '@nestjs/config';
import { SupabaseModule } from './supabase/supabase.module.js';
import { TenantsModule } from './tenants/tenants.module.js';
import { ProductsModule } from './products/products.module.js';
import { OrdersModule } from './orders/orders.module.js';
import { RidersModule } from './riders/riders.module.js';
import { BranchesModule } from './branches/branches.module.js';
import { UsersModule } from './users/users.module.js';
import { BannersModule } from './banners/banners.module.js';
import { CategoriesModule } from './categories/categories.module.js';
import { CouponsModule } from './coupons/coupons.module.js';
import { NotificationsModule } from './notifications/notifications.module.js';
import { MetricsModule } from './metrics/metrics.module.js';
import { UploadsModule } from './uploads/uploads.module.js';
import { SeedModule } from './seed/seed.module.js';
import { WhatsAppModule } from './whatsapp/whatsapp.module.js';
import { PlansModule } from './plans/plans.module.js';
import { SupportModule } from './support/support.module.js';
import { AppController } from './app.controller.js';
import { AppService } from './app.service.js';
import { SecurityModule } from './common/security/security.module.js';
import { RateLimiterMiddleware } from './common/security/rate-limiter.middleware.js';

@Module({
  imports: [
    ConfigModule.forRoot({
      isGlobal: true,
      envFilePath: ['.env', 'backend/.env'],
    }),
    SecurityModule,
    SupabaseModule,
    PlansModule,
    TenantsModule,
    ProductsModule,
    OrdersModule,
    RidersModule,
    BranchesModule,
    UsersModule,
    BannersModule,
    CategoriesModule,
    CouponsModule,
    NotificationsModule,
    MetricsModule,
    UploadsModule,
    SeedModule,
    WhatsAppModule,
    SupportModule,
  ],
  controllers: [AppController],
  providers: [AppService],
})
export class AppModule implements NestModule {
  configure(consumer: MiddlewareConsumer) {
    consumer.apply(RateLimiterMiddleware).forRoutes('*');
  }
}
