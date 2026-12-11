import { Injectable, NotFoundException, InternalServerErrorException, ForbiddenException, BadRequestException } from '@nestjs/common';
import * as fs from 'fs';
import * as path from 'path';
import { SupabaseService } from '../supabase/supabase.service.js';
import { UsersService } from '../users/users.service.js';
import { PlansService } from '../plans/plans.service.js';

@Injectable()
export class BranchesService {
  private metadataFilePath = path.join(process.cwd(), 'data', 'branch_metadata.json');

  constructor(
    private supabase: SupabaseService,
    private usersService: UsersService,
    private plansService: PlansService,
  ) { }

  private loadMetadata(): Record<string, any> {
    try {
      if (fs.existsSync(this.metadataFilePath)) {
        const raw = fs.readFileSync(this.metadataFilePath, 'utf-8');
        return JSON.parse(raw);
      }
    } catch (_) { }
    return {};
  }

  private saveBranchMetadata(branchId: string, metadata: Record<string, any>) {
    try {
      const data = this.loadMetadata();
      data[branchId] = { ...(data[branchId] || {}), ...metadata };
      const dir = path.dirname(this.metadataFilePath);
      if (!fs.existsSync(dir)) fs.mkdirSync(dir, { recursive: true });
      fs.writeFileSync(this.metadataFilePath, JSON.stringify(data, null, 2), 'utf-8');
    } catch (e) {
      console.warn('[BranchesService] Error saving branch metadata:', e);
    }
  }

  private getBranchMetadata(branchId: string): Record<string, any> {
    try {
      const data = this.loadMetadata();
      return data[branchId] || {};
    } catch (_) {
      return {};
    }
  }

  private getVenezuelaTime(): { weekday: string; curMin: number; hourStr: string; timeStr: string } {
    try {
      const d = new Date();
      const formatter = new Intl.DateTimeFormat('es-VE', {
        timeZone: 'America/Caracas',
        weekday: 'long',
        hour: '2-digit',
        minute: '2-digit',
        hour12: false
      });
      const parts = formatter.formatToParts(d);
      let weekday = '';
      let hour = 0;
      let minute = 0;
      for (const p of parts) {
        if (p.type === 'weekday') weekday = p.value.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '');
        if (p.type === 'hour') hour = parseInt(p.value, 10);
        if (p.type === 'minute') minute = parseInt(p.value, 10);
      }
      const hh = String(hour).padStart(2, '0');
      const mm = String(minute).padStart(2, '0');
      return {
        weekday: weekday || 'lunes',
        curMin: hour * 60 + minute,
        hourStr: `${hh}:${mm}`,
        timeStr: `${hh}:${mm}`
      };
    } catch (_) {
      const d = new Date();
      const days = ['domingo', 'lunes', 'martes', 'miercoles', 'jueves', 'viernes', 'sabado'];
      const hour = d.getUTCHours() - 4; // UTC-4 fallback
      const normH = hour < 0 ? hour + 24 : hour;
      const min = d.getUTCMinutes();
      return {
        weekday: days[d.getDay()],
        curMin: normH * 60 + min,
        hourStr: `${String(normH).padStart(2, '0')}:${String(min).padStart(2, '0')}`,
        timeStr: `${String(normH).padStart(2, '0')}:${String(min).padStart(2, '0')}`
      };
    }
  }

  calculateScheduleStatus(businessHours: any): {
    isOpen: boolean;
    openStr: string;
    closeStr: string;
    isOpenToday: boolean;
    label: string;
  } {
    if (businessHours?.forceOpen === true || businessHours?.force_open === true) {
      return {
        isOpen: true,
        openStr: '00:00',
        closeStr: '23:59',
        isOpenToday: true,
        label: 'Abierto 24 Horas'
      };
    }

    if (businessHours?.isOpenToday === false) {
      return {
        isOpen: false,
        openStr: businessHours?.open || '11:00',
        closeStr: businessHours?.close || '23:00',
        isOpenToday: false,
        label: 'Pausado temporalmente'
      };
    }

    const fallbackOpen = businessHours?.open || '11:00';
    const fallbackClose = businessHours?.close || '23:00';
    const scheduleDays = businessHours?.scheduleDays || [];

    const vzla = this.getVenezuelaTime();
    const todayName = vzla.weekday;

    if (Array.isArray(scheduleDays) && scheduleDays.length > 0) {
      const todayConfig = scheduleDays.find((d: any) => {
        if (!d || !d.day) return false;
        const norm = String(d.day).toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '');
        return norm === todayName;
      });

      if (todayConfig) {
        if (todayConfig.open === false) {
          return {
            isOpen: false,
            openStr: todayConfig.from || fallbackOpen,
            closeStr: todayConfig.to || fallbackClose,
            isOpenToday: false,
            label: 'Cerrado hoy'
          };
        }

        const openStr = todayConfig.from || fallbackOpen;
        const closeStr = todayConfig.to || fallbackClose;
        const [openH, openM] = openStr.split(':').map(Number);
        const [closeH, closeM] = closeStr.split(':').map(Number);
        const curMin = vzla.curMin;
        const oMin = (isNaN(openH) ? 11 : openH) * 60 + (isNaN(openM) ? 0 : openM);
        const cMin = (isNaN(closeH) ? 23 : closeH) * 60 + (isNaN(closeM) ? 0 : closeM);

        let isOpen = false;
        if (cMin > oMin) {
          isOpen = curMin >= oMin && curMin < cMin;
        } else {
          // Horario trasnoche (ej: 18:00 a 02:00)
          isOpen = curMin >= oMin || curMin < cMin;
        }

        return {
          isOpen,
          openStr,
          closeStr,
          isOpenToday: true,
          label: isOpen ? `Abierto • Cierra a las ${closeStr}` : `Cerrado • Abre a las ${openStr}`
        };
      }
    }

    // Fallback general sin scheduleDays detallado
    const [openH, openM] = fallbackOpen.split(':').map(Number);
    const [closeH, closeM] = fallbackClose.split(':').map(Number);
    const curMin = vzla.curMin;
    const oMin = (isNaN(openH) ? 11 : openH) * 60 + (isNaN(openM) ? 0 : openM);
    const cMin = (isNaN(closeH) ? 23 : closeH) * 60 + (isNaN(closeM) ? 0 : closeM);

    let isOpen = false;
    if (cMin > oMin) {
      isOpen = curMin >= oMin && curMin < cMin;
    } else {
      isOpen = curMin >= oMin || curMin < cMin;
    }

    return {
      isOpen,
      openStr: fallbackOpen,
      closeStr: fallbackClose,
      isOpenToday: true,
      label: isOpen ? `Abierto • Cierra a las ${fallbackClose}` : `Cerrado • Abre a las ${fallbackOpen}`
    };
  }

  hasValidPaymentMethods(branch: any): boolean {
    if (!branch) return false;

    // Resolve credentials
    const rawCreds = Array.isArray(branch.branch_payment_credentials)
      ? branch.branch_payment_credentials[0]
      : (branch.branch_payment_credentials || branch.payment_credentials || branch.paymentCredentials || {});

    const pm = rawCreds.pago_movil || {};
    const zelle = rawCreds.zelle || {};

    const pmPhone = String(pm.phone || rawCreds.pago_movil_phone || rawCreds.pagoMovilPhone || branch.pagoMovilPhone || '').replace(/\D/g, '');
    const pmBank = String(pm.bank_name || rawCreds.pago_movil_bank || rawCreds.pagoMovilBank || branch.pagoMovilBank || '').trim();
    const pmId = String(pm.id_number || rawCreds.pago_movil_id_number || rawCreds.pagoMovilIdNumber || branch.pagoMovilIdNumber || '').replace(/\D/g, '');

    const isRealPagoMovil = Boolean(
      pmBank.length >= 2 &&
      pmPhone.length >= 10 &&
      !pmPhone.includes('1234567') &&
      pmPhone !== '04140000000' &&
      pmPhone !== '04121234567' &&
      pmId.length >= 5 &&
      !pmId.includes('50123456') &&
      !pmId.includes('12345678') &&
      pmId !== '00000000'
    );

    const zelleEmail = String(zelle.email || rawCreds.zelle_email || rawCreds.zelleEmail || branch.zelleEmail || '').trim();
    const isRealZelle = Boolean(zelleEmail.includes('@') && zelleEmail.length >= 5);

    let rawMethods = branch.accepted_payment_methods ??
      branch.acceptedPaymentMethods ??
      branch.currency_settings?.acceptedPaymentMethods ??
      branch.currencySettings?.acceptedPaymentMethods;

    let methods: string[] = [];
    if (Array.isArray(rawMethods)) {
      methods = rawMethods;
    } else if (rawMethods && typeof rawMethods === 'object') {
      methods = Object.keys(rawMethods).filter(k => Boolean(rawMethods[k]));
    }

    const normalizedMethods = methods.map(m => {
      const s = String(m).toLowerCase().trim();
      if (s === 'pago_movil') return 'mobile_transfer';
      if (s === 'efectivo') return 'cash_usd';
      if (s === 'tarjeta') return 'card_terminal';
      return s;
    });

    if (normalizedMethods.length === 0) {
      return false;
    }

    const validMethods = normalizedMethods.filter(method => {
      if (method === 'mobile_transfer') {
        return isRealPagoMovil;
      }
      if (method === 'zelle') {
        return isRealZelle;
      }
      if (method === 'cash_usd' || method === 'cash_local' || method === 'card_terminal') {
        return true;
      }
      return false;
    });

    return validMethods.length > 0;
  }

  private mergeBranchWithMetadata(branch: any, parentTenant?: any): any {
    if (!branch) return branch;
    const meta = this.getBranchMetadata(branch.id);
    const tenant = parentTenant || branch.tenants || {};

    const exchangeRate = Number(branch.exchange_rate ?? meta.exchange_rate ?? meta.currency_settings?.exchangeRate ?? tenant.exchange_rate ?? 45.50);
    const baseCurrency = branch.base_currency ?? meta.base_currency ?? meta.currency_settings?.baseCurrency ?? tenant.base_currency ?? 'USD';
    const displayMode = branch.display_mode ?? meta.display_mode ?? meta.currency_settings?.displayMode ?? tenant.display_mode ?? 'usd_and_bs';
    const tagline = branch.tagline ?? meta.tagline ?? tenant.tagline ?? '';
    const accentColor = branch.accent_color ?? meta.accent_color ?? tenant.accent_color ?? '#f97316';
    const defaultLogo = 'https://images.unsplash.com/photo-1550547660-d9450f859349?w=500&auto=format&fit=crop&q=80';
    const defaultBanner = 'https://images.unsplash.com/photo-1504674900247-0877df9cc836?w=1200&auto=format&fit=crop&q=80';
    const logoUrl = branch.logo_url || meta.logo_url || tenant.logo_url || tenant.branding?.logoUrl || defaultLogo;
    const bannerUrl = branch.banner_url || meta.banner_url || tenant.banner_url || tenant.branding?.bannerUrl || defaultBanner;

    const rawCs = branch.currency_settings || branch.currencySettings || meta.currency_settings || {};
    const currencySettings = {
      ...rawCs,
      baseCurrency,
      displayMode,
      exchangeRate,
      lastRateUpdate: meta.currency_settings?.lastRateUpdate || rawCs.lastRateUpdate || new Date().toISOString(),
      ...(rawCs.isAgeRestricted !== undefined ? { isAgeRestricted: Boolean(rawCs.isAgeRestricted) } : {}),
    };

    const defaultDeliveryTiers = [
      { id: 'tier_1', minKm: 0, maxKm: 2, price: 1.50 },
      { id: 'tier_2', minKm: 2, maxKm: 5, price: 3.00 },
      { id: 'tier_3', minKm: 5, maxKm: 8, price: 4.50 }
    ];

    const deliveryTiers = branch.delivery_tiers ?? meta.delivery_tiers ?? meta.deliveryTiers ?? tenant.delivery_tiers ?? defaultDeliveryTiers;
    const rawCreds = Array.isArray(branch.branch_payment_credentials)
      ? branch.branch_payment_credentials[0]
      : (branch.branch_payment_credentials || branch.payment_credentials || branch.paymentCredentials || meta.payment_credentials || meta.paymentCredentials || null);

    let acceptedPaymentMethods: string[] = branch.accepted_payment_methods ?? meta.accepted_payment_methods ?? meta.acceptedPaymentMethods ?? tenant.accepted_payment_methods ?? tenant.acceptedPaymentMethods ?? [];
    if (!Array.isArray(acceptedPaymentMethods)) acceptedPaymentMethods = [];
    if (acceptedPaymentMethods.length === 0 && rawCreds) {
      const inferred: string[] = [];
      const pmCred = rawCreds.pago_movil || {};
      const zCred = rawCreds.zelle || {};
      const hasPm = (pmCred.enabled === true || Boolean(rawCreds.pagoMovilPhone || pmCred.phone)) &&
        Boolean(pmCred.bank_name || rawCreds.pagoMovilBank || rawCreds.pago_movil_bank);
      if (hasPm) inferred.push('mobile_transfer');
      if (rawCreds.cash_usd?.enabled === true) inferred.push('cash_usd');
      if (zCred.enabled === true && Boolean(zCred.email || rawCreds.zelleEmail || rawCreds.zelle_email)) inferred.push('zelle');
      if (inferred.length > 0) acceptedPaymentMethods = inferred;
    }

    const pm = rawCreds?.pago_movil || {};
    const zelle = rawCreds?.zelle || {};

    const rawBank = pm.bank_name || rawCreds?.pago_movil_bank || rawCreds?.pagoMovilBank || branch.pagoMovilBank || '';
    const rawPhone = pm.phone || rawCreds?.pago_movil_phone || rawCreds?.pagoMovilPhone || branch.pagoMovilPhone || '';
    const rawIdNumber = pm.id_number || rawCreds?.pago_movil_id_number || rawCreds?.pagoMovilIdNumber || branch.pagoMovilIdNumber || '';
    const rawAccountName = pm.account_name || rawCreds?.pago_movil_account_name || rawCreds?.pagoMovilAccountName || branch.pagoMovilAccountName || '';
    const zelleEmail = zelle.email || rawCreds?.zelle_email || rawCreds?.zelleEmail || branch.zelleEmail || '';
    const zelleAccountName = zelle.account_name || rawCreds?.zelle_account_name || rawCreds?.zelleAccountName || branch.zelleAccountName || '';

    const paymentCredentials = {
      pagoMovilBank: rawBank,
      pagoMovilPhone: rawPhone,
      pagoMovilIdNumber: rawIdNumber,
      pagoMovilAccountName: rawAccountName,
      zelleEmail: zelleEmail,
      zelleAccountName: zelleAccountName,
      isActive: Boolean(pm.enabled ?? rawCreds?.is_active ?? (rawPhone && rawBank))
    };

    const hasValidPayment = this.hasValidPaymentMethods({
      ...branch,
      accepted_payment_methods: acceptedPaymentMethods,
      branch_payment_credentials: rawCreds,
      paymentCredentials
    });

    const rawBh = branch.business_hours ?? meta.business_hours ?? tenant.business_hours ?? { open: '08:00', close: '23:00', isOpenToday: true };
    const scheduleDays = rawBh?.scheduleDays || meta.business_hours?.scheduleDays || tenant.business_hours?.scheduleDays || null;
    const businessHours = {
      open: rawBh?.open || '08:00',
      close: rawBh?.close || '23:00',
      isOpenToday: rawBh?.isOpenToday ?? true,
      scheduleDays: scheduleDays
    };
    const scheduleStatus = this.calculateScheduleStatus(businessHours);
    const openTime = scheduleStatus.openStr;
    const closeTime = scheduleStatus.closeStr;

    return {
      ...branch,
      tagline,
      accent_color: accentColor,
      accentColor,
      logo_url: logoUrl,
      logoUrl,
      banner_url: bannerUrl,
      bannerUrl,
      exchange_rate: exchangeRate,
      exchangeRate,
      base_currency: baseCurrency,
      baseCurrency,
      display_mode: displayMode,
      displayMode,
      currency_settings: currencySettings,
      currencySettings,
      delivery_tiers: deliveryTiers,
      deliveryTiers,
      accepted_payment_methods: acceptedPaymentMethods,
      acceptedPaymentMethods,
      payment_credentials: paymentCredentials,
      paymentCredentials,
      has_valid_payment_methods: hasValidPayment,
      hasValidPaymentMethods: hasValidPayment,
      business_hours: {
        ...businessHours,
        open: businessHours.open,
        close: businessHours.close,
        isOpenNow: scheduleStatus.isOpen,
        isOpenToday: scheduleStatus.isOpenToday,
        label: scheduleStatus.label
      },
      businessHours: {
        ...businessHours,
        open: businessHours.open,
        close: businessHours.close,
        isOpenNow: scheduleStatus.isOpen,
        isOpenToday: scheduleStatus.isOpenToday,
        label: scheduleStatus.label
      },
      openTime,
      closeTime,
      open_time: openTime,
      close_time: closeTime,
      is_open_now: scheduleStatus.isOpen,
      isOpenNow: scheduleStatus.isOpen,
      branding: {
        accentColor,
        logoUrl,
        bannerUrl
      }
    };
  }

  async findAll(companyId?: string, onlyActive = false) {
    const client = this.supabase.getClient();
    let query = client
      .from('branches')
      .select('*, branch_payment_credentials(*), tenants(id, name, slug)')
      .order('created_at', { ascending: true });

    if (companyId) {
      query = query.eq('company_id', companyId);
    }

    if (onlyActive) {
      query = query.eq('status', 'active');
    }

    const { data, error } = await query;
    if (error) {
      throw new InternalServerErrorException(`Error fetching branches: ${error.message}`);
    }
    const branchList = data || [];

    // Enriquecer cada sucursal con las credenciales aisladas y su metadata personalizada
    try {
      const allUsers = await this.usersService.findAll(companyId);
      return branchList.map((branch: any) => {
        const isMain = branch.is_main || branch.name?.toLowerCase().includes('principal') || false;
        const assignedCollab = allUsers.find((u: any) => u.branch_id === branch.id);
        const enriched = {
          ...branch,
          is_main: isMain,
          manager_email: branch.email || assignedCollab?.email || null,
          manager_name: branch.manager_name || assignedCollab?.name || null,
        };
        return this.mergeBranchWithMetadata(enriched, branch.tenants);
      });
    } catch (_) {
      return branchList.map(b => this.mergeBranchWithMetadata(b, b.tenants));
    }
  }

  async findPending() {
    const client = this.supabase.getClient();
    const { data, error } = await client
      .from('branches')
      .select('*, branch_payment_credentials(*), tenants(id, name, slug)')
      .eq('status', 'pending_approval')
      .order('created_at', { ascending: false });

    if (error) {
      throw new InternalServerErrorException(`Error fetching pending branches: ${error.message}`);
    }
    return (data || []).map(b => this.mergeBranchWithMetadata(b, b.tenants));
  }

  async findById(id: string) {
    const client = this.supabase.getClient();
    const { data, error } = await client
      .from('branches')
      .select('*, branch_payment_credentials(*), tenants(id, name, slug)')
      .eq('id', id)
      .single();

    if (error || !data) {
      throw new NotFoundException(`Sucursal con id '${id}' no encontrada`);
    }

    try {
      const allUsers = await this.usersService.findAll(data.company_id);
      const assignedCollab = allUsers.find((u: any) => u.branch_id === data.id);
      const isMain = data.is_main || data.name?.toLowerCase().includes('principal') || false;
      const enriched = {
        ...data,
        is_main: isMain,
        manager_email: data.email || assignedCollab?.email || null,
        manager_name: data.manager_name || assignedCollab?.name || null,
      };
      return this.mergeBranchWithMetadata(enriched, data.tenants);
    } catch (_) {
      return this.mergeBranchWithMetadata(data, data.tenants);
    }
  }

  async create(companyId: string, branchPayload: any) {
    const client = this.supabase.getClient();

    // Validar límite de sucursales según el plan de suscripción del comercio
    await this.plansService.checkLimit(companyId, 'branch');

    // Regla de Negocio: Una sucursal secundaria no puede crear sucursales.
    // Solo la sede principal o el dueño del comercio pueden crear sucursales.
    if (branchPayload.creatorRole && !['SUPER_ADMIN', 'MERCHANT_OWNER'].includes(branchPayload.creatorRole)) {
      throw new ForbiddenException('Una sucursal no tiene permisos para crear sucursales. Esta acción solo puede realizarla la Sede Principal.');
    }
    if (branchPayload.creatorBranchId && branchPayload.creatorBranchId !== 'all') {
      throw new ForbiddenException('Una sucursal no tiene permisos para crear sucursales. Esta acción solo puede realizarla la Sede Principal.');
    }

    const name = branchPayload.name?.trim() || 'Nueva Sucursal';
    const slug = branchPayload.slug || name.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/(^-|-$)/g, '');
    const managerEmail = (branchPayload.managerEmail || branchPayload.email)?.trim().toLowerCase() || null;
    const managerName = branchPayload.managerName?.trim() || `Encargado ${name}`;

    const { data: newBranch, error: branchErr } = await client
      .from('branches')
      .insert({
        company_id: companyId,
        name: name,
        slug: slug,
        phone: branchPayload.phone || '+584120000000',
        whatsapp_number: branchPayload.whatsapp || branchPayload.whatsapp_number || '584120000000',
        address: branchPayload.address || 'Dirección de la sucursal',
        latitude: Number(branchPayload.latitude) || 10.026743,
        longitude: Number(branchPayload.longitude) || -69.257153,
        delivery_radius_km: Number(branchPayload.deliveryRadiusKm || branchPayload.delivery_radius_km) || 8.0,
        base_delivery_fee: Number(branchPayload.baseDeliveryFee || branchPayload.base_delivery_fee) || 2.50,
        min_order_amount: Number(branchPayload.minOrderAmount || branchPayload.min_order_amount) || 5.00,
        business_hours: {
          open: branchPayload.openTime || '11:00',
          close: branchPayload.closeTime || '23:00',
          isOpenToday: true,
        },
        status: 'pending_approval',
        email: managerEmail,
        manager_name: managerName,
        is_main: false,
      })
      .select()
      .single();

    if (branchErr) {
      throw new InternalServerErrorException(`Error creating branch: ${branchErr.message}`);
    }

    // Insert direct payment credentials
    const credentials = branchPayload.paymentCredentials || branchPayload.payment_credentials || {};
    const hasPagoMovil = Boolean(credentials.pagoMovilPhone || branchPayload.pagoMovilPhone);
    await client.from('branch_payment_credentials').insert({
      branch_id: newBranch.id,
      pago_movil: {
        enabled: hasPagoMovil,
        bank_name: credentials.pagoMovilBank || branchPayload.pagoMovilBank || '',
        phone: credentials.pagoMovilPhone || branchPayload.pagoMovilPhone || '',
        id_number: credentials.pagoMovilIdNumber || branchPayload.pagoMovilIdNumber || '',
        account_name: credentials.pagoMovilAccountName || branchPayload.pagoMovilAccountName || '',
      },
      zelle: {
        enabled: Boolean(credentials.zelleEmail || branchPayload.zelleEmail),
        email: credentials.zelleEmail || branchPayload.zelleEmail || '',
        account_name: credentials.zelleAccountName || branchPayload.zelleAccountName || '',
      },
      cash_usd: { enabled: true },
    });

    // Crear cuenta de colaborador con credenciales independientes para esta sucursal
    if (managerEmail) {
      try {
        await this.usersService.create(companyId, {
          name: managerName,
          email: managerEmail,
          phone: branchPayload.phone || branchPayload.whatsapp || '',
          role: 'MERCHANT_MANAGER',
          branch_id: newBranch.id,
          branch_name: newBranch.name,
          password: branchPayload.managerPassword || branchPayload.password || '123456',
          avatar_url: `https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=150`,
        });
      } catch (err: any) {
        console.warn('[BranchesService] Advertencia creando credenciales de sucursal:', err.message);
      }
    }

    return this.findById(newBranch.id);
  }

  async approve(id: string, approvedBy?: string) {
    const client = this.supabase.getClient();
    const { data, error } = await client
      .from('branches')
      .update({
        status: 'active',
        approved_at: new Date().toISOString(),
        approved_by: approvedBy || null,
        rejection_reason: null,
        updated_at: new Date().toISOString(),
      })
      .eq('id', id)
      .select()
      .single();

    if (error) {
      throw new InternalServerErrorException(`Error approving branch: ${error.message}`);
    }
    return data;
  }

  async reject(id: string, reason?: string) {
    const client = this.supabase.getClient();
    const { data, error } = await client
      .from('branches')
      .update({
        status: 'rejected',
        rejection_reason: reason || 'Información de ubicación o fiscal no válida.',
        updated_at: new Date().toISOString(),
      })
      .eq('id', id)
      .select()
      .single();

    if (error) {
      throw new InternalServerErrorException(`Error rejecting branch: ${error.message}`);
    }
    return data;
  }

  private async uploadBase64IfPresent(dataUri: string, prefix: string): Promise<string> {
    if (!dataUri || typeof dataUri !== 'string' || !dataUri.startsWith('data:image/')) {
      return dataUri;
    }
    try {
      const matches = dataUri.match(/^data:([A-Za-z-+/]+);base64,(.+)$/);
      if (!matches || matches.length !== 3) return dataUri;
      const mime = matches[1];
      let ext = 'webp';
      if (mime.includes('png')) ext = 'png';
      else if (mime.includes('gif')) ext = 'gif';
      else if (mime.includes('svg')) ext = 'svg';
      else if (mime.includes('jpeg') || mime.includes('jpg')) ext = 'jpg';
      const buffer = Buffer.from(matches[2], 'base64');
      const fileId = `${prefix}-${Date.now()}.${ext}`;

      const client = this.supabase.getClient();
      const bucket = 'merchant-assets';
      const { data, error } = await client.storage.from(bucket).upload(fileId, buffer, { contentType: mime, upsert: true });
      if (!error && data) {
        const pub = client.storage.from(bucket).getPublicUrl(fileId);
        if (pub.data?.publicUrl) return pub.data.publicUrl;
      }
    } catch (err: any) {
      console.warn(`[BranchesService] Error subiendo imagen a Supabase Storage: ${err.message}`);
    }
    return dataUri;
  }

  async update(id: string, branchPayload: any) {
    const client = this.supabase.getClient();

    // 1. Guardar metadata local de la sucursal (marca, monedas, tasas, tiers)
    const metaToSave: Record<string, any> = {};
    if (branchPayload.tagline !== undefined) metaToSave.tagline = branchPayload.tagline;
    if (branchPayload.accentColor !== undefined || branchPayload.accent_color !== undefined) {
      metaToSave.accent_color = branchPayload.accentColor || branchPayload.accent_color;
    }
    if (branchPayload.logoUrl !== undefined || branchPayload.logo_url !== undefined) {
      let lUrl = branchPayload.logoUrl || branchPayload.logo_url;
      if (lUrl && lUrl.startsWith('data:image/')) {
        lUrl = await this.uploadBase64IfPresent(lUrl, `branch-logo-${id.slice(0, 8)}`);
      }
      metaToSave.logo_url = lUrl;
    }
    if (branchPayload.bannerUrl !== undefined || branchPayload.banner_url !== undefined) {
      let bUrl = branchPayload.bannerUrl || branchPayload.banner_url;
      if (bUrl && bUrl.startsWith('data:image/')) {
        bUrl = await this.uploadBase64IfPresent(bUrl, `branch-banner-${id.slice(0, 8)}`);
      }
      metaToSave.banner_url = bUrl;
    }
    if (branchPayload.exchangeRate !== undefined || branchPayload.exchange_rate !== undefined) {
      metaToSave.exchange_rate = Number(branchPayload.exchangeRate ?? branchPayload.exchange_rate);
    }
    if (branchPayload.baseCurrency !== undefined || branchPayload.base_currency !== undefined) {
      metaToSave.base_currency = branchPayload.baseCurrency || branchPayload.base_currency;
    }
    if (branchPayload.displayMode !== undefined || branchPayload.display_mode !== undefined) {
      metaToSave.display_mode = branchPayload.displayMode || branchPayload.display_mode;
    }
    if (branchPayload.currencySettings !== undefined || branchPayload.currency_settings !== undefined) {
      const existingMeta = this.getBranchMetadata(id);
      metaToSave.currency_settings = {
        ...(existingMeta.currency_settings || {}),
        ...(branchPayload.currencySettings || branchPayload.currency_settings),
      };
    }
    if (branchPayload.deliveryTiers !== undefined || branchPayload.delivery_tiers !== undefined) {
      metaToSave.delivery_tiers = branchPayload.deliveryTiers || branchPayload.delivery_tiers;
    }
    if (branchPayload.acceptedPaymentMethods !== undefined || branchPayload.accepted_payment_methods !== undefined) {
      metaToSave.accepted_payment_methods = branchPayload.acceptedPaymentMethods || branchPayload.accepted_payment_methods;
      metaToSave.acceptedPaymentMethods = metaToSave.accepted_payment_methods;
    }
    if (branchPayload.openTime || branchPayload.closeTime || branchPayload.businessHours || branchPayload.business_hours || branchPayload.scheduleDays) {
      const bh = branchPayload.businessHours || branchPayload.business_hours || {};
      const sDays = branchPayload.scheduleDays || bh.scheduleDays || branchPayload.schedule_days || null;
      metaToSave.business_hours = {
        open: branchPayload.openTime || bh.open || '11:00',
        close: branchPayload.closeTime || bh.close || '23:00',
        isOpenToday: bh.isOpenToday ?? true,
        scheduleDays: sDays
      };
    }

    if (Object.keys(metaToSave).length > 0) {
      this.saveBranchMetadata(id, metaToSave);
    }

    const updateData: any = { updated_at: new Date().toISOString() };

    if (branchPayload.name !== undefined) updateData.name = branchPayload.name.trim();
    if (branchPayload.address !== undefined) updateData.address = branchPayload.address.trim();
    if (branchPayload.phone !== undefined) updateData.phone = branchPayload.phone;
    if (branchPayload.whatsapp !== undefined || branchPayload.whatsapp_number !== undefined) {
      updateData.whatsapp_number = branchPayload.whatsapp || branchPayload.whatsapp_number;
    }
    if (branchPayload.latitude !== undefined) updateData.latitude = Number(branchPayload.latitude);
    if (branchPayload.longitude !== undefined) updateData.longitude = Number(branchPayload.longitude);
    if (branchPayload.deliveryRadiusKm !== undefined || branchPayload.delivery_radius_km !== undefined) {
      updateData.delivery_radius_km = Number(branchPayload.deliveryRadiusKm || branchPayload.delivery_radius_km);
    }
    if (branchPayload.baseDeliveryFee !== undefined || branchPayload.base_delivery_fee !== undefined) {
      updateData.base_delivery_fee = Number(branchPayload.baseDeliveryFee || branchPayload.base_delivery_fee);
    }
    if (branchPayload.minOrderAmount !== undefined || branchPayload.min_order_amount !== undefined) {
      updateData.min_order_amount = Number(branchPayload.minOrderAmount || branchPayload.min_order_amount);
    }
    if (branchPayload.deliveryTiers !== undefined || branchPayload.delivery_tiers !== undefined) {
      updateData.delivery_tiers = branchPayload.deliveryTiers || branchPayload.delivery_tiers;
    }
    if (metaToSave.accent_color !== undefined) updateData.accent_color = metaToSave.accent_color;
    if (metaToSave.logo_url !== undefined) updateData.logo_url = metaToSave.logo_url;
    if (metaToSave.banner_url !== undefined) updateData.banner_url = metaToSave.banner_url;
    if (metaToSave.tagline !== undefined) updateData.tagline = metaToSave.tagline;
    if (metaToSave.exchange_rate !== undefined) updateData.exchange_rate = metaToSave.exchange_rate;
    if (metaToSave.base_currency !== undefined) updateData.base_currency = metaToSave.base_currency;
    if (metaToSave.display_mode !== undefined) updateData.display_mode = metaToSave.display_mode;
    if (metaToSave.currency_settings !== undefined) updateData.currency_settings = metaToSave.currency_settings;

    if (branchPayload.openTime || branchPayload.closeTime || branchPayload.businessHours || branchPayload.business_hours || branchPayload.scheduleDays) {
      const bh = branchPayload.businessHours || branchPayload.business_hours || {};
      const sDays = branchPayload.scheduleDays || bh.scheduleDays || branchPayload.schedule_days || null;
      updateData.business_hours = {
        open: branchPayload.openTime || bh.open || '11:00',
        close: branchPayload.closeTime || bh.close || '23:00',
        isOpenToday: bh.isOpenToday ?? true,
        scheduleDays: sDays
      };
    }

    const managerEmail = (branchPayload.managerEmail || branchPayload.email)?.trim().toLowerCase();
    if (managerEmail !== undefined) updateData.email = managerEmail;
    if (branchPayload.managerName !== undefined) updateData.manager_name = branchPayload.managerName.trim();

    let updatedBranch: any = null;
    const { data: updateRes, error } = await client
      .from('branches')
      .update(updateData)
      .eq('id', id)
      .select()
      .single();

    if (error) {
      console.warn(`[BranchesService] Fallback de actualización en branches (posibles columnas pendientes): ${error.message}`);
      const basicData: any = { updated_at: new Date().toISOString() };
      const basicCols = ['name', 'address', 'phone', 'whatsapp_number', 'latitude', 'longitude', 'delivery_radius_km', 'base_delivery_fee', 'min_order_amount', 'business_hours', 'email', 'manager_name'];
      for (const col of basicCols) {
        if (updateData[col] !== undefined) basicData[col] = updateData[col];
      }
      const { data: fallbackData, error: fbError } = await client
        .from('branches')
        .update(basicData)
        .eq('id', id)
        .select()
        .single();
      if (fbError) {
        throw new InternalServerErrorException(`Error updating branch: ${fbError.message}`);
      }
      updatedBranch = fallbackData;
    } else {
      updatedBranch = updateRes;
    }

    // Si viene actualización de credenciales de usuario para esta sede
    if (managerEmail || branchPayload.managerPassword) {
      try {
        const allUsers = await this.usersService.findAll(updatedBranch.company_id);
        const existingCollab = allUsers.find((u: any) => u.branch_id === id || u.email === managerEmail);
        if (existingCollab) {
          const collabUpdate: any = {};
          if (branchPayload.managerName) collabUpdate.name = branchPayload.managerName.trim();
          if (branchPayload.phone) collabUpdate.phone = branchPayload.phone;
          if (branchPayload.managerPassword) collabUpdate.password = branchPayload.managerPassword;
          await this.usersService.update(existingCollab.id, collabUpdate);
        } else if (managerEmail) {
          await this.usersService.create(updatedBranch.company_id, {
            name: branchPayload.managerName || `Encargado ${updatedBranch.name}`,
            email: managerEmail,
            phone: branchPayload.phone || '',
            role: 'MERCHANT_MANAGER',
            branch_id: id,
            branch_name: updatedBranch.name,
            password: branchPayload.managerPassword || '123456',
          });
        }
      } catch (err: any) {
        console.warn('[BranchesService] Error actualizando usuario de sede:', err.message);
      }
    }

    // Actualizar credenciales de pago si vienen incluidas
    const credentials = branchPayload.paymentCredentials || branchPayload.payment_credentials;
    if (credentials) {
      const pmBank = credentials.pagoMovilBank || credentials.pago_movil_bank || branchPayload.pagoMovilBank || branchPayload.pago_movil_bank;
      const pmPhone = credentials.pagoMovilPhone || credentials.pago_movil_phone || branchPayload.pagoMovilPhone || branchPayload.pago_movil_phone;
      const pmIdNumber = credentials.pagoMovilIdNumber || credentials.pago_movil_id_number || branchPayload.pagoMovilIdNumber || branchPayload.pago_movil_id_number;
      const pmAccountName = credentials.pagoMovilAccountName || credentials.pago_movil_account_name || branchPayload.pagoMovilAccountName || branchPayload.pago_movil_account_name;

      const pm = (pmBank || pmPhone) ? {
        enabled: true,
        bank_name: pmBank || '',
        phone: pmPhone || '',
        id_number: pmIdNumber || '',
        account_name: pmAccountName || '',
      } : undefined;

      const zEmail = credentials.zelleEmail || credentials.zelle_email || branchPayload.zelleEmail || branchPayload.zelle_email;
      const zAccount = credentials.zelleAccountName || credentials.zelle_account_name || branchPayload.zelleAccountName || branchPayload.zelle_account_name || '';

      const zelle = zEmail ? {
        enabled: true,
        email: zEmail,
        account_name: zAccount,
      } : undefined;

      const credUpdate: any = { branch_id: id, updated_at: new Date().toISOString() };
      if (pm) credUpdate.pago_movil = pm;
      if (zelle) credUpdate.zelle = zelle;

      await client
        .from('branch_payment_credentials')
        .upsert(credUpdate, { onConflict: 'branch_id' });

      try {
        await client
          .from('branches')
          .update({ payment_credentials: credUpdate })
          .eq('id', id);
      } catch (_) { }
    }

    // Si la sucursal editada es la Sede Principal, sincronizar con la tabla tenants
    if (updatedBranch.name && updatedBranch.name.includes('(Sede Principal)')) {
      const tenantUpdate: any = { updated_at: new Date().toISOString() };
      if (updateData.address !== undefined) tenantUpdate.address = updateData.address;
      if (updateData.latitude !== undefined) tenantUpdate.latitude = updateData.latitude;
      if (updateData.longitude !== undefined) tenantUpdate.longitude = updateData.longitude;
      if (updateData.delivery_radius_km !== undefined) tenantUpdate.delivery_radius_km = updateData.delivery_radius_km;
      if (updateData.base_delivery_fee !== undefined) tenantUpdate.base_delivery_fee = updateData.base_delivery_fee;
      if (updateData.phone !== undefined) tenantUpdate.phone = updateData.phone;
      if (updateData.whatsapp_number !== undefined) tenantUpdate.whatsapp_number = updateData.whatsapp_number;

      if (metaToSave.business_hours) {
        try {
          const tMetaPath = path.resolve(process.cwd(), 'data', 'tenants_metadata.json');
          let tData: Record<string, any> = {};
          if (fs.existsSync(tMetaPath)) {
            tData = JSON.parse(fs.readFileSync(tMetaPath, 'utf-8'));
          }
          tData[updatedBranch.company_id] = {
            ...(tData[updatedBranch.company_id] || {}),
            business_hours: metaToSave.business_hours
          };
          fs.writeFileSync(tMetaPath, JSON.stringify(tData, null, 2), 'utf-8');
        } catch (_) { }
      }

      await client.from('tenants').update(tenantUpdate).eq('id', updatedBranch.company_id);
    }

    return this.findById(id);
  }

  async delete(id: string, userRole?: string, userBranchId?: string) {
    const client = this.supabase.getClient();

    // 1. Regla de Negocio: Permisos (Solo Dueño o SuperAdmin)
    if (userRole && !['SUPER_ADMIN', 'MERCHANT_OWNER'].includes(userRole)) {
      throw new ForbiddenException('Una sucursal no tiene permisos para eliminar sucursales. Esta acción solo puede realizarla la Sede Principal.');
    }
    if (userBranchId && userBranchId !== 'all' && userRole !== 'SUPER_ADMIN') {
      throw new ForbiddenException('Una sucursal no tiene permisos para eliminar sucursales. Esta acción solo puede realizarla la Sede Principal.');
    }

    // 2. Obtener sucursal actual
    const { data: branch, error: findErr } = await client
      .from('branches')
      .select('*')
      .eq('id', id)
      .single();

    if (findErr || !branch) {
      throw new NotFoundException(`Sucursal con id '${id}' no encontrada`);
    }

    // 3. Proteger la Sede Principal (No se puede eliminar la Sede Principal del comercio)
    if (branch.is_main || branch.name?.toLowerCase().includes('principal') || branch.slug?.toLowerCase().includes('principal')) {
      throw new BadRequestException('No es posible eliminar la Sede Principal (Matriz) del comercio.');
    }

    // 4. Eliminar usuarios/colaboradores asignados a esta sucursal (y sus credenciales de acceso)
    try {
      const allUsers = await this.usersService.findAll(branch.company_id);
      const branchUsers = allUsers.filter((u: any) => u.branch_id === id);
      for (const u of branchUsers) {
        await this.usersService.delete(u.id);
      }
      // Asegurar borrado en base de datos central store_collaborators
      await client.from('store_collaborators').delete().eq('branch_id', id);
    } catch (e: any) {
      console.warn('[BranchesService] Advertencia eliminando usuarios de la sucursal:', e.message);
    }

    // 5. Eliminar credenciales de pago asociadas a esta sucursal
    try {
      await client.from('branch_payment_credentials').delete().eq('branch_id', id);
    } catch (_) { }

    // 6. Eliminar inventario y productos exclusivos asociados a esta sucursal
    try {
      await client.from('branch_inventory').delete().eq('branch_id', id);
    } catch (_) { }
    try {
      await client.from('products').delete().eq('branch_id', id);
    } catch (_) { }

    // 7. Desvincular órdenes históricas de esta sucursal (para conservar reportes de ventas)
    try {
      await client.from('orders').update({ branch_id: null }).eq('branch_id', id);
    } catch (_) { }

    // 8. Desvincular repartidores/motorizados asignados a esta sede
    try {
      await client.from('riders').update({ branch_id: null }).eq('branch_id', id);
    } catch (_) { }
    try {
      const ridersPath = path.resolve(process.cwd(), 'data', 'riders_storage.json');
      if (fs.existsSync(ridersPath)) {
        const ridersList = JSON.parse(fs.readFileSync(ridersPath, 'utf-8'));
        if (Array.isArray(ridersList)) {
          let modified = false;
          for (const rider of ridersList) {
            if (rider.branch_id === id) {
              rider.branch_id = null;
              modified = true;
            }
          }
          if (modified) {
            fs.writeFileSync(ridersPath, JSON.stringify(ridersList, null, 2), 'utf-8');
          }
        }
      }
    } catch (_) { }

    // 9. Eliminar la sucursal física
    const { error: delErr } = await client
      .from('branches')
      .delete()
      .eq('id', id);

    if (delErr) {
      throw new InternalServerErrorException(`Error eliminando la sucursal: ${delErr.message}`);
    }

    return {
      success: true,
      message: `Sucursal "${branch.name}" y todos sus datos asociados fueron eliminados correctamente.`
    };
  }

  async toggleStatus(id: string, isOpen?: boolean, status?: string, userRole?: string, userBranchId?: string) {
    const client = this.supabase.getClient();

    // 1. Obtener la sucursal actual
    const { data: branch, error: findErr } = await client
      .from('branches')
      .select('*')
      .eq('id', id)
      .single();

    if (findErr || !branch) {
      throw new NotFoundException(`Sucursal con id '${id}' no encontrada`);
    }

    // 2. Regla de Negocio de Permisos:
    // - SUPER_ADMIN o MERCHANT_OWNER pueden desactivar/activar cualquier sucursal del comercio.
    // - El encargado de una sucursal secundaria (ej: MERCHANT_MANAGER) PUEDE pausar/activar SU PROPIA sucursal (userBranchId === id).
    // - Una sucursal secundaria NO puede pausar o modificar otras sucursales ajenas.
    const isOwnerOrAdmin = ['SUPER_ADMIN', 'MERCHANT_OWNER'].includes(userRole || '') && (!userBranchId || userBranchId === 'all');
    const isSelfBranch = Boolean(userBranchId && userBranchId === id);

    if (!isOwnerOrAdmin && !isSelfBranch) {
      throw new ForbiddenException('No tienes permisos para modificar el estado de esta sucursal. Solo puedes pausar o reactivar tu propia sucursal asignada o ser la Sede Principal.');
    }

    // 3. Determinar el nuevo estado operativo
    const currentBh = branch.business_hours || {};
    const currentOpen = currentBh.isOpenToday ?? (branch.status === 'active');
    const newIsOpen = isOpen !== undefined ? isOpen : !currentOpen;
    const newStatus = status || (newIsOpen ? 'active' : 'inactive');

    const meta = this.getBranchMetadata(id);
    const existingSDays = currentBh.scheduleDays || meta.business_hours?.scheduleDays || null;

    const updatePayload: any = {
      status: branch.status === 'pending_approval' ? 'pending_approval' : newStatus,
      business_hours: {
        ...currentBh,
        open: currentBh.open || meta.business_hours?.open || '08:00',
        close: currentBh.close || meta.business_hours?.close || '23:00',
        isOpenToday: newIsOpen,
        scheduleDays: existingSDays
      },
      updated_at: new Date().toISOString()
    };

    meta.business_hours = updatePayload.business_hours;
    this.saveBranchMetadata(id, meta);

    const { data: updated, error: updateErr } = await client
      .from('branches')
      .update(updatePayload)
      .eq('id', id)
      .select('*, branch_payment_credentials(*), tenants(id, name, slug)')
      .single();

    if (updateErr) {
      throw new InternalServerErrorException(`Error actualizando el estado de la sucursal: ${updateErr.message}`);
    }

    return {
      success: true,
      isOpen: newIsOpen,
      status: updated.status,
      branch: updated,
      message: newIsOpen
        ? `Sucursal "${branch.name}" reactivada exitosamente. Ya está recibiendo pedidos.`
        : `Sucursal "${branch.name}" desactivada temporalmente (pausada). No recibirá nuevos pedidos hasta que sea reactivada.`
    };
  }

  async getSubscriptionPlans() {
    return this.plansService.getAllPlans();
  }
}
