import { Controller, Get, Post, Patch, Delete, Body, Param, Query, UseGuards } from '@nestjs/common';
import { BannersService, Banner } from './banners.service.js';
import { JwtAuthGuard, RolesGuard } from '../common/security/auth.guard.js';
import { Roles } from '../common/security/roles.decorator.js';

@Controller(['api/banners', 'banners'])
export class BannersController {
  constructor(private readonly bannersService: BannersService) {}

  @Get()
  findAll(@Query('all') all?: string): Promise<Banner[]> {
    const onlyActive = all !== 'true';
    return this.bannersService.findAll(onlyActive);
  }

  @Get(':id')
  findById(@Param('id') id: string): Promise<Banner> {
    return this.bannersService.findById(id);
  }

  @Post()
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN')
  create(@Body() payload: Partial<Banner>): Promise<Banner> {
    return this.bannersService.create(payload);
  }

  @Patch(':id')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN')
  update(@Param('id') id: string, @Body() payload: Partial<Banner>): Promise<Banner> {
    return this.bannersService.update(id, payload);
  }

  @Delete(':id')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN')
  delete(@Param('id') id: string): Promise<{ success: boolean }> {
    return this.bannersService.delete(id).then(success => ({ success }));
  }
}

