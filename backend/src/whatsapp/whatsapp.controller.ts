import { Body, Controller, Delete, Get, Param, Post, Put, Query, UseGuards } from '@nestjs/common';
import { WhatsAppService } from './whatsapp.service.js';
import { JwtAuthGuard, RolesGuard } from '../common/security/auth.guard.js';
import { Roles } from '../common/security/roles.decorator.js';

@Controller('api/whatsapp')
export class WhatsAppController {
  constructor(private readonly whatsappService: WhatsAppService) { }

  // ==========================================
  // INSTANCIAS & CONEXIÓN
  // ==========================================

  @Get('instance/:tenantId')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN', 'MERCHANT_OWNER', 'MERCHANT_MANAGER', 'MERCHANT_DISPATCH')
  async getInstance(
    @Param('tenantId') tenantId: string,
    @Query('branchId') branchId?: string,
  ) {
    return this.whatsappService.getInstance(tenantId, branchId);
  }

  @Post('instance/:tenantId/connect')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN', 'MERCHANT_OWNER', 'MERCHANT_MANAGER', 'MERCHANT_DISPATCH')
  async connectInstance(
    @Param('tenantId') tenantId: string,
    @Query('branchId') branchId?: string,
  ) {
    return this.whatsappService.connectInstance(tenantId, branchId);
  }

  @Post('instance/:tenantId/disconnect')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN', 'MERCHANT_OWNER', 'MERCHANT_MANAGER', 'MERCHANT_DISPATCH')
  async disconnectInstance(
    @Param('tenantId') tenantId: string,
    @Query('branchId') branchId?: string,
  ) {
    return this.whatsappService.disconnectInstance(tenantId, branchId);
  }

  @Put('instance/:tenantId/settings')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN', 'MERCHANT_OWNER', 'MERCHANT_MANAGER', 'MERCHANT_DISPATCH')
  async updateSettings(
    @Param('tenantId') tenantId: string,
    @Body() settings: { greeting_message?: string; auto_reply_enabled?: boolean; pause_duration_minutes?: number },
    @Query('branchId') branchId?: string,
  ) {
    return this.whatsappService.updateSettings(tenantId, settings, branchId);
  }

  // ==========================================
  // WEBHOOK (Evolution API)
  // ==========================================

  @Post('webhook')
  async handleWebhook(@Body() payload: any) {
    return this.whatsappService.handleWebhook(payload);
  }

  // ==========================================
  // BANDEJA DE MENSAJERÍA EN VIVO (LIVE CHAT)
  // ==========================================

  @Get('conversations/:tenantId')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN', 'MERCHANT_OWNER', 'MERCHANT_MANAGER', 'MERCHANT_DISPATCH')
  async getConversations(@Param('tenantId') tenantId: string) {
    return this.whatsappService.getConversations(tenantId);
  }

  @Get('conversations/:conversationId/messages')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN', 'MERCHANT_OWNER', 'MERCHANT_MANAGER', 'MERCHANT_DISPATCH')
  async getMessages(@Param('conversationId') conversationId: string) {
    return this.whatsappService.getMessages(conversationId);
  }

  @Post('conversations/:conversationId/send')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN', 'MERCHANT_OWNER', 'MERCHANT_MANAGER', 'MERCHANT_DISPATCH')
  async sendMessage(
    @Param('conversationId') conversationId: string,
    @Body('text') text: string,
  ) {
    return this.whatsappService.sendAgentMessage(conversationId, text);
  }

  @Post('conversations/:conversationId/toggle-mode')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN', 'MERCHANT_OWNER', 'MERCHANT_MANAGER', 'MERCHANT_DISPATCH')
  async toggleMode(
    @Param('conversationId') conversationId: string,
    @Body('mode') mode: 'bot' | 'human',
    @Body('minutes') minutes?: number,
  ) {
    return this.whatsappService.toggleConversationMode(conversationId, mode, minutes);
  }

  @Post('conversations/:tenantId/resume-all-bots')
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles('SUPER_ADMIN', 'MERCHANT_OWNER', 'MERCHANT_MANAGER', 'MERCHANT_DISPATCH')
  async resumeAllBots(@Param('tenantId') tenantId: string) {
    return this.whatsappService.resumeAllBots(tenantId);
  }

  @Delete('conversations/:conversationId')
  async deleteConversation(@Param('conversationId') conversationId: string) {
    return this.whatsappService.deleteConversation(conversationId);
  }

  @Delete('conversations/tenant/:tenantId/clear-all')
  async clearAllConversations(@Param('tenantId') tenantId: string) {
    return this.whatsappService.clearAllConversations(tenantId);
  }
}
