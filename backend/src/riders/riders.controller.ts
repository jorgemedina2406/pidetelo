import { Controller, Get, Post, Delete, Param, Body, Query, Req, UseGuards } from '@nestjs/common';
import { ApiTags, ApiOperation, ApiResponse, ApiQuery } from '@nestjs/swagger';
import { RidersService } from './riders.service.js';
import { JwtAuthGuard, RolesGuard } from '../common/security/auth.guard.js';
import { Roles } from '../common/security/roles.decorator.js';

@ApiTags('Riders & GPS Telemetry')
@Controller('api/riders')
export class RidersController {
  constructor(private readonly ridersService: RidersService) {}

  @Get()
  @ApiOperation({ summary: 'Listar repartidores' })
  @ApiQuery({ name: 'tenantId', required: false })
  @ApiQuery({ name: 'branchId', required: false })
  findAll(
    @Query('tenantId') tenantId?: string,
    @Query('branchId') branchId?: string,
  ) {
    return this.ridersService.findAll(tenantId, branchId);
  }

  @Get('sync-profiles')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN')
  @ApiOperation({ summary: 'Sincronizar perfiles de usuario con rol RIDER a la tabla riders' })
  syncProfilesGet() {
    return this.ridersService.syncProfilesRiders();
  }

  @Post('sync-profiles')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN')
  @ApiOperation({ summary: 'Sincronizar perfiles de usuario con rol RIDER a la tabla riders' })
  syncProfilesPost() {
    return this.ridersService.syncProfilesRiders();
  }

  @Get('dispatch-pool')
  @ApiOperation({ summary: 'Obtener motorizados propios y de red cercana para asignación en comercios con filtros reales' })
  @ApiQuery({ name: 'tenantId', required: true })
  @ApiQuery({ name: 'branchId', required: false })
  @ApiQuery({ name: 'lat', required: false })
  @ApiQuery({ name: 'lng', required: false })
  @ApiQuery({ name: 'minRating', required: false })
  @ApiQuery({ name: 'maxDistanceKm', required: false })
  @ApiQuery({ name: 'minDeliveries', required: false })
  findDispatchPool(
    @Query('tenantId') tenantId: string,
    @Query('branchId') branchId?: string,
    @Query('lat') lat?: string,
    @Query('lng') lng?: string,
    @Query('minRating') minRating?: string,
    @Query('maxDistanceKm') maxDistanceKm?: string,
    @Query('minDeliveries') minDeliveries?: string,
  ) {
    const numLat = lat ? parseFloat(lat) : undefined;
    const numLng = lng ? parseFloat(lng) : undefined;
    const numRating = minRating ? parseFloat(minRating) : undefined;
    const numMaxDist = maxDistanceKm ? parseFloat(maxDistanceKm) : undefined;
    const numMinDeliv = minDeliveries ? parseInt(minDeliveries, 10) : undefined;
    return this.ridersService.findDispatchPool(tenantId, branchId, numLat, numLng, numRating, numMaxDist, numMinDeliv);
  }

  @Post(':id/rate')
  @ApiOperation({ summary: 'Calificar servicio del motorizado por parte del cliente al completar entrega' })
  rateRider(
    @Param('id') riderId: string,
    @Body() body: { rating: number; orderId?: string; comment?: string },
  ) {
    return this.ridersService.rateRider(riderId, body.rating, body.orderId, body.comment);
  }

  @Get(':id/reviews')
  @ApiOperation({ summary: 'Obtener las reseñas y valoraciones del motorizado' })
  getRiderReviews(@Param('id') riderId: string) {
    return this.ridersService.getRiderReviews(riderId);
  }

  @Post('register-with-verification')
  @ApiOperation({ summary: 'Registrar nuevo repartidor con verificación automática biométrica, de documento y anti-bots' })
  registerWithVerification(@Req() req: any, @Body() body: any) {
    const rawIp =
      (req?.headers?.['x-forwarded-for'] as string) ||
      req?.socket?.remoteAddress ||
      req?.ip ||
      'unknown';
    return this.ridersService.registerWithVerification({
      ...body,
      clientIp: String(rawIp),
    });
  }

  @Post(':id/verify-certification')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN')
  @ApiOperation({ summary: 'Aprobar o rechazar certificación de documentos de un motorizado por parte del Super Admin' })
  verifyCertification(
    @Param('id') id: string,
    @Body() body: { isApproved: boolean; notes?: string },
  ) {
    return this.ridersService.verifyCertification(id, body.isApproved, body.notes);
  }

  @Post(':id/resubmit-verification')
  @ApiOperation({ summary: 'Reenviar cédula y selfie para nueva verificación IA y revisión manual' })
  resubmitVerification(
    @Param('id') id: string,
    @Body() body: { id_document_image: string; selfie_image: string },
  ) {
    return this.ridersService.resubmitVerification(id, body);
  }

  @Post()
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN', 'MERCHANT_OWNER', 'MERCHANT_MANAGER', 'MERCHANT_DISPATCH')
  @ApiOperation({ summary: 'Registrar nuevo repartidor con credenciales' })
  create(
    @Body()
    body: {
      tenant_id?: string;
      branch_id?: string;
      name: string;
      email?: string;
      password?: string;
      phone: string;
      vehicle_plate: string;
      vehicle_type?: string;
      national_id?: string;
    },
  ) {
    return this.ridersService.create(body);
  }

  @Post('login')
  @ApiOperation({ summary: 'Autenticar repartidor con correo o usuario y contraseña' })
  login(
    @Body()
    body: {
      email: string;
      password: string;
    },
  ) {
    return this.ridersService.login(body.email, body.password);
  }

  @Get(':id')
  @ApiOperation({ summary: 'Obtener datos de un repartidor' })
  findById(@Param('id') id: string) {
    return this.ridersService.findById(id);
  }

  @Delete(':id')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN', 'MERCHANT_OWNER', 'MERCHANT_MANAGER', 'MERCHANT_DISPATCH')
  @ApiOperation({ summary: 'Eliminar repartidor de la sucursal' })
  delete(
    @Param('id') id: string,
    @Query('branchId') branchId?: string,
  ) {
    return this.ridersService.delete(id, branchId);
  }

  @Post(':id/location')
  @ApiOperation({ summary: 'Actualizar ubicación GPS del repartidor' })
  updateLocation(
    @Param('id') id: string,
    @Body() body: { lat: number; lng: number },
  ) {
    return this.ridersService.updateLocation(id, body.lat, body.lng);
  }

  @Post(':id/profile')
  @ApiOperation({ summary: 'Actualizar perfil completo del repartidor' })
  updateProfile(
    @Param('id') id: string,
    @Body() body: any,
  ) {
    return this.ridersService.updateProfile(id, body);
  }

  @Post('telemetry')
  @ApiOperation({ summary: 'Registrar paquete de telemetría GPS en tiempo real' })
  saveTelemetry(
    @Body()
    telemetry: {
      rider_id: string;
      order_id?: string;
      latitude: number;
      longitude: number;
      speed_kmh?: number;
      heading?: number;
      battery_level?: number;
    },
  ) {
    return this.ridersService.saveTelemetry(telemetry);
  }

  @Get(':id/merchant-balances')
  @ApiOperation({ summary: 'Obtener desglose de saldos acumulados por comercio y política de liquidación del motorizado' })
  getMerchantBalances(@Param('id') id: string) {
    return this.ridersService.getMerchantBalances(id);
  }

  @Post(':id/withdrawals')
  @ApiOperation({ summary: 'Solicitar retiro a un comercio específico (disponible solo si el comercio opera a Libre Demanda)' })
  createWithdrawal(@Param('id') id: string, @Body() dto: any) {
    return this.ridersService.createWithdrawal(id, dto);
  }

  @Get('orders/:orderId/telemetry')
  @ApiOperation({ summary: 'Consultar historial de telemetría de un pedido para la ruta en el mapa' })
  getOrderTelemetry(@Param('orderId') orderId: string) {
    return this.ridersService.getOrderTelemetry(orderId);
  }
}
