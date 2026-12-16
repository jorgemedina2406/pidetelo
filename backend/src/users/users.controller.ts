import { Controller, Get, Post, Put, Delete, Param, Body, Query, Headers, Req, UseGuards } from '@nestjs/common';
import { ApiTags, ApiOperation, ApiResponse, ApiQuery } from '@nestjs/swagger';
import { UsersService, CreateStoreUserDto } from './users.service.js';
import { JwtAuthGuard, RolesGuard } from '../common/security/auth.guard.js';
import { Roles } from '../common/security/roles.decorator.js';

@ApiTags('Store Users')
@Controller('api')
export class UsersController {
  constructor(private readonly usersService: UsersService) {}

  @Get('auth/me')
  @UseGuards(JwtAuthGuard)
  @ApiOperation({ summary: 'Obtener la identidad y rol verificado del token actual' })
  getMe(@Req() req: any) {
    return req.user;
  }

  @Get('users')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN')
  @ApiOperation({ summary: 'Obtener todos los usuarios registrados en la plataforma (Super Admin)' })
  findAllGlobal() {
    return this.usersService.findAllPlatformUsers();
  }

  @Get('tenants/:tenantId/users')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN', 'MERCHANT_OWNER', 'MERCHANT_MANAGER', 'MERCHANT_KITCHEN', 'MERCHANT_DISPATCH')
  @ApiOperation({ summary: 'Obtener todos los colaboradores de un comercio (filtrable por branchId)' })
  @ApiQuery({ name: 'branchId', required: false, type: String })
  findAllForTenant(
    @Param('tenantId') tenantId: string,
    @Query('branchId') branchId?: string,
  ) {
    return this.usersService.findAll(tenantId, branchId);
  }

  @Post('tenants/:tenantId/users')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN', 'MERCHANT_OWNER', 'MERCHANT_MANAGER')
  @ApiOperation({ summary: 'Crear un nuevo colaborador para el comercio y asignarlo a una sucursal' })
  createForTenant(
    @Param('tenantId') tenantId: string,
    @Body() payload: any,
  ) {
    return this.usersService.create(tenantId, payload);
  }

  @Put('tenants/:tenantId/users/:id')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN', 'MERCHANT_OWNER', 'MERCHANT_MANAGER')
  @ApiOperation({ summary: 'Actualizar rol, sucursal o datos de un colaborador' })
  updateForTenant(
    @Param('tenantId') tenantId: string,
    @Param('id') id: string,
    @Body() payload: any,
  ) {
    return this.usersService.update(id, payload);
  }

  @Delete('tenants/:tenantId/users/:id')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN', 'MERCHANT_OWNER', 'MERCHANT_MANAGER')
  @ApiOperation({ summary: 'Eliminar o dar de baja a un colaborador del comercio' })
  deleteForTenant(
    @Param('tenantId') tenantId: string,
    @Param('id') id: string,
  ) {
    return this.usersService.delete(id);
  }

  @Delete('users/:id')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN')
  @ApiOperation({ summary: 'Eliminar usuario globalmente de la plataforma (Super Admin)' })
  deletePlatformUser(@Param('id') id: string, @Query('email') email?: string) {
    return this.usersService.deletePlatformUser(id, email);
  }

  @Put('users/:id/toggle-active')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN')
  @ApiOperation({ summary: 'Activar o desactivar usuario de la plataforma (Super Admin)' })
  togglePlatformUserActive(
    @Param('id') id: string,
    @Body() body: { email?: string; isActive: boolean },
  ) {
    return this.usersService.togglePlatformUserActive(id, body.email, body.isActive);
  }

  @Get('users/:id/favorites')
  @ApiOperation({ summary: 'Obtener comercios favoritos persistidos de un cliente' })
  getFavorites(@Param('id') id: string) {
    return this.usersService.getUserFavorites(id);
  }

  @Put('users/:id/favorites')
  @ApiOperation({ summary: 'Guardar comercios favoritos persistidos de un cliente' })
  saveFavorites(
    @Param('id') id: string,
    @Body() body: { favorites?: string[]; email?: string },
  ) {
    return this.usersService.saveUserFavorites(id, Array.isArray(body?.favorites) ? body.favorites : [], body?.email);
  }

  @Get('users/:id')
  @ApiOperation({ summary: 'Obtener información de un usuario por su ID' })
  findById(@Param('id') id: string) {
    return this.usersService.findById(id);
  }

  @Post('users/login')
  @ApiOperation({ summary: 'Iniciar sesión para colaboradores y encargados de sucursal' })
  login(@Body() body: { email: string; password?: string }) {
    return this.usersService.login(body.email, body.password);
  }

  @Get('auth/register-challenge')
  @ApiOperation({ summary: 'Generar reto humano firmado (anti-bots) para registro de clientes' })
  getRegisterChallenge() {
    return this.usersService.getRegistrationChallenge();
  }

  @Post('auth/register-customer')
  @ApiOperation({ summary: 'Registrar nuevo cliente con validación anti-bots y confirmación inmediata' })
  registerCustomer(
    @Req() req: any,
    @Body()
    body: {
      email: string;
      password: string;
      name: string;
      phone?: string;
      challengeToken?: string;
      challengeAnswer?: string;
      website?: string;
      honeypot?: string;
    },
  ) {
    const rawIp =
      (req?.headers?.['x-forwarded-for'] as string) ||
      req?.socket?.remoteAddress ||
      req?.ip ||
      'unknown';
    return this.usersService.registerCustomer({
      ...body,
      clientIp: String(rawIp),
    });
  }

  @Post('auth/delete-account')
  @ApiOperation({ summary: 'Eliminar permanentemente la cuenta y datos personales de un cliente autenticado' })
  deleteAccount(
    @Headers('authorization') authorization: string | undefined,
    @Body() body: { email?: string; password?: string; accessToken?: string },
  ) {
    const token =
      authorization?.replace(/^Bearer\s+/i, '').trim() ||
      body?.accessToken?.trim() ||
      undefined;
    return this.usersService.deleteCustomerAccount({
      accessToken: token,
      email: body?.email,
      password: body?.password,
    });
  }

  @Post('auth/request-account-deletion')
  @ApiOperation({ summary: 'Registrar solicitud de eliminación de cuenta (p. ej. usuarios OAuth o sin clave)' })
  requestAccountDeletion(@Body() body: { email: string; reason?: string }) {
    return this.usersService.requestAccountDeletion(body);
  }
}
