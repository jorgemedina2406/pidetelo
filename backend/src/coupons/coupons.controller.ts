import { Controller, Get, Post, Patch, Delete, Body, Param, UseGuards } from '@nestjs/common';
import { CouponsService } from './coupons.service.js';
import { JwtAuthGuard, RolesGuard } from '../common/security/auth.guard.js';
import { Roles } from '../common/security/roles.decorator.js';

@Controller(['api/coupons', 'coupons'])
export class CouponsController {
  constructor(private readonly couponsService: CouponsService) { }

  @Get()
  async getAllCoupons() {
    return this.couponsService.findAll();
  }

  @Get('tenant/:tenantId')
  async getByTenant(@Param('tenantId') tenantId: string) {
    return this.couponsService.findByTenant(tenantId);
  }

  @Post()
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN', 'MERCHANT_OWNER', 'MERCHANT_MANAGER')
  async createCoupon(@Body() payload: any) {
    return this.couponsService.create(payload);
  }

  @Patch(':id')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN', 'MERCHANT_OWNER', 'MERCHANT_MANAGER')
  async updateCoupon(@Param('id') id: string, @Body() payload: any) {
    return this.couponsService.update(id, payload);
  }

  @Delete(':id')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN', 'MERCHANT_OWNER', 'MERCHANT_MANAGER')
  async deleteCoupon(@Param('id') id: string) {
    return { success: await this.couponsService.delete(id) };
  }

  @Post(':id/notify')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN', 'MERCHANT_OWNER', 'MERCHANT_MANAGER')
  async notifyCustomers(
    @Param('id') id: string,
    @Body() body: { condition?: string; tenantName?: string; customMessage?: string }
  ) {
    return this.couponsService.notifyCustomers(id, body?.condition, body?.tenantName, body?.customMessage);
  }

  @Post('validate')
  async validateCoupon(@Body() body: { tenantId: string; code: string; orderAmount: number }) {
    return this.couponsService.validate(body.tenantId, body.code, Number(body.orderAmount) || 0);
  }
}
