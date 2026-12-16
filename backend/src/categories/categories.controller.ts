import { Controller, Get, Post, Patch, Delete, Body, Param, Query, UseGuards } from '@nestjs/common';
import { CategoriesService } from './categories.service.js';
import { JwtAuthGuard, RolesGuard } from '../common/security/auth.guard.js';
import { Roles } from '../common/security/roles.decorator.js';

@Controller(['api/categories', 'categories'])
export class CategoriesController {
  constructor(private readonly categoriesService: CategoriesService) {}

  @Get()
  async getCategories(@Query('includeInactive') includeInactive?: string) {
    const shouldInclude = includeInactive === 'true';
    return this.categoriesService.findAll(shouldInclude);
  }

  @Post()
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN')
  async createCategory(@Body() payload: any) {
    return this.categoriesService.create(payload);
  }

  @Patch(':id')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN')
  async updateCategory(@Param('id') id: string, @Body() payload: any) {
    return this.categoriesService.update(id, payload);
  }

  @Delete(':id')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN')
  async deleteCategory(@Param('id') id: string) {
    return { success: await this.categoriesService.delete(id) };
  }
}

