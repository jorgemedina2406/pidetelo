import { Controller, Get, Post, Param, Put, Patch, Body, Query, UseGuards } from '@nestjs/common';
import { ApiTags, ApiOperation, ApiResponse, ApiQuery } from '@nestjs/swagger';
import { TenantsService } from './tenants.service.js';
import { JwtAuthGuard, RolesGuard } from '../common/security/auth.guard.js';
import { Roles } from '../common/security/roles.decorator.js';

@ApiTags('Tenants')
@Controller('api/tenants')
export class TenantsController {
  constructor(private readonly tenantsService: TenantsService) {}

  @Get()
  @ApiOperation({ summary: 'Obtener todos los comercios (activos o todos si all=true)' })
  @ApiQuery({ name: 'all', required: false, type: Boolean })
  @ApiResponse({ status: 200, description: 'Lista de comercios' })
  findAll(@Query('all') all?: string) {
    return this.tenantsService.findAll(all === 'true');
  }

  @Post()
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN')
  @ApiOperation({ summary: 'Dar de alta un nuevo comercio y crear su usuario administrador' })
  create(@Body() payload: any) {
    return this.tenantsService.create(payload);
  }

  @Get('reviews/all')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN')
  @ApiOperation({ summary: 'Obtener todas las reseñas de todos los comercios para Super Admin' })
  getAllReviews(@Query('tenantId') tenantId?: string) {
    return this.tenantsService.getAllReviews(tenantId);
  }

  @Get(':slug')
  @ApiOperation({ summary: 'Obtener información de un comercio por su slug o ID' })
  findBySlug(@Param('slug') slug: string) {
    // Si parece UUID, buscamos por id, sino por slug
    const isUuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(slug);
    if (isUuid) {
      return this.tenantsService.findById(slug);
    }
    return this.tenantsService.findBySlug(slug);
  }

  @Put(':id')
  @Patch(':id')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN', 'MERCHANT_OWNER', 'MERCHANT_MANAGER')
  @ApiOperation({ summary: 'Actualizar configuración o perfil del comercio' })
  update(@Param('id') id: string, @Body() updateData: any) {
    return this.tenantsService.update(id, updateData);
  }

  @Get(':id/reviews')
  @ApiOperation({ summary: 'Obtener reseñas y valoraciones reales de un comercio o sucursal' })
  getReviews(@Param('id') id: string, @Query('branchId') branchId?: string) {
    return this.tenantsService.getTenantReviews(id, branchId);
  }

  @Post(':id/reviews')
  @ApiOperation({ summary: 'Publicar una reseña y valoración con estrellas para un comercio' })
  createReview(@Param('id') id: string, @Body() body: any) {
    return this.tenantsService.createTenantReview(id, body);
  }

  @Get(':id/payout-policy')
  @ApiOperation({ summary: 'Consultar la política de liquidación y pago a motorizados del comercio' })
  getPayoutPolicy(@Param('id') id: string) {
    return this.tenantsService.getPayoutPolicy(id);
  }

  @Put(':id/payout-policy')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN', 'MERCHANT_OWNER', 'MERCHANT_MANAGER')
  @ApiOperation({ summary: 'Actualizar la política de liquidación y pago a motorizados del comercio' })
  updatePayoutPolicy(@Param('id') id: string, @Body() policy: any) {
    return this.tenantsService.updatePayoutPolicy(id, policy);
  }

  @Post(':id/payout-reminder-email')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN', 'MERCHANT_OWNER', 'MERCHANT_MANAGER')
  @ApiOperation({ summary: 'Enviar recordatorio por correo electrónico con el corte de liquidación de motorizados' })
  sendPayoutReminderEmail(@Param('id') id: string, @Body() summary: any) {
    return this.tenantsService.sendPayoutReminderEmail(id, summary);
  }
}
