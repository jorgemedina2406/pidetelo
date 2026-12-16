import { Controller, Post, UseGuards, ForbiddenException } from '@nestjs/common';
import { ApiTags, ApiOperation, ApiResponse } from '@nestjs/swagger';
import { SeedService } from './seed.service.js';
import { JwtAuthGuard, RolesGuard } from '../common/security/auth.guard.js';
import { Roles } from '../common/security/roles.decorator.js';

@ApiTags('Database Seeding')
@Controller('api/seed')
export class SeedController {
  constructor(private readonly seedService: SeedService) {}

  @Post()
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN')
  @ApiOperation({ summary: 'Poblar la base de datos con comercios, categorías, productos reales, extras y pedido de prueba' })
  @ApiResponse({ status: 201, description: 'Datos insertados exitosamente en Supabase' })
  seedDatabase() {
    if (process.env.NODE_ENV === 'production') {
      throw new ForbiddenException('Seed deshabilitado en producción.');
    }
    return this.seedService.seedAll();
  }
}
