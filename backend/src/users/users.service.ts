import { Injectable, NotFoundException, InternalServerErrorException, ConflictException, UnauthorizedException, BadRequestException, Optional } from '@nestjs/common';
import { SupabaseService } from '../supabase/supabase.service.js';
import { PlansService } from '../plans/plans.service.js';
import { LoginBruteForceService } from '../common/security/login-brute-force.service.js';
import { AntiBotService } from '../common/security/anti-bot.service.js';
import { JwtAuthService } from '../common/security/jwt-auth.service.js';
import { randomUUID } from 'crypto';
import * as fs from 'fs';
import * as path from 'path';

export class CreateStoreUserDto {
  name!: string;
  email!: string;
  phone?: string;
  role!: string;
  branch_id?: string | null;
  branch_name?: string;
  password?: string;
  avatar_url?: string;
}

@Injectable()
export class UsersService {
  private localUsers = new Map<string, any>();
  private storageFilePath = path.resolve(process.cwd(), 'data', 'users_storage.json');

  constructor(
    private supabase: SupabaseService,
    private plansService: PlansService,
    @Optional() private bruteForce?: LoginBruteForceService,
    @Optional() private antiBot?: AntiBotService,
    @Optional() private jwtAuth?: JwtAuthService,
  ) {
    this.loadFromDisk();
  }

  private loadFromDisk(): void {
    try {
      const dir = path.dirname(this.storageFilePath);
      if (!fs.existsSync(dir)) {
        fs.mkdirSync(dir, { recursive: true });
      }

      if (fs.existsSync(this.storageFilePath)) {
        const raw = fs.readFileSync(this.storageFilePath, 'utf-8');
        const list = JSON.parse(raw);
        if (Array.isArray(list)) {
          this.localUsers.clear();
          for (const u of list) {
            if (u && u.id) {
              this.localUsers.set(u.id, u);
            }
          }
        }
      }
    } catch (err) {
      console.warn('[UsersService] Error leyendo users_storage.json:', err);
    }
  }

  private saveToDisk(): void {
    try {
      const dir = path.dirname(this.storageFilePath);
      if (!fs.existsSync(dir)) {
        fs.mkdirSync(dir, { recursive: true });
      }
      const array = Array.from(this.localUsers.values());
      fs.writeFileSync(this.storageFilePath, JSON.stringify(array, null, 2), 'utf-8');
    } catch (err) {
      console.warn('[UsersService] Error guardando users_storage.json:', err);
    }
  }

  async findAll(tenantId?: string, branchId?: string) {
    try {
      const client = this.supabase.getClient();
      let query = client
        .from('store_collaborators')
        .select('*, branches(id, name, address)')
        .order('created_at', { ascending: true });

      if (tenantId) {
        query = query.eq('tenant_id', tenantId);
      }
      if (branchId && branchId !== 'all') {
        query = query.eq('branch_id', branchId);
      }

      const { data, error } = await query;
      if (!error && data) {
        return data.map(item => ({
          id: item.id,
          tenant_id: item.tenant_id,
          branch_id: item.branch_id,
          branch_name: item.branches?.name || (item.branch_id ? 'Sucursal' : 'Todas las Sedes (Acceso Global)'),
          name: item.name,
          email: item.email,
          phone: item.phone,
          role: item.role,
          avatar_url: item.avatar_url,
          is_active: item.is_active,
          created_at: item.created_at,
          updated_at: item.updated_at
        }));
      }
    } catch (e) {
      console.warn('[UsersService] Error consultando store_collaborators de Supabase:', e);
    }

    return [];
  }

  async findById(id: string) {
    const user = this.localUsers.get(id);
    if (!user) {
      throw new NotFoundException(`Usuario con id '${id}' no encontrado`);
    }
    return user;
  }

  async findAllPlatformUsers() {
    const usersMap = new Map<string, any>();
    const client = this.supabase.getClient();

    const normalizeRole = (role: string | undefined | null): string => {
      if (!role) return 'CUSTOMER';
      const r = role.toUpperCase().trim();
      if (r === 'SUPERADMIN' || r === 'SUPER_ADMIN') return 'SUPER_ADMIN';
      if (r === 'MERCHANT_ADMIN' || r === 'ADMIN' || r === 'MERCHANT_OWNER' || r === 'OWNER') return 'MERCHANT_OWNER';
      if (r === 'BRANCH_MANAGER' || r === 'MANAGER' || r === 'MERCHANT_MANAGER') return 'MERCHANT_MANAGER';
      if (r === 'KITCHEN' || r === 'MERCHANT_KITCHEN' || r === 'COCINA') return 'MERCHANT_KITCHEN';
      if (r === 'DISPATCH' || r === 'MERCHANT_DISPATCH' || r === 'DESPACHO') return 'MERCHANT_DISPATCH';
      if (r === 'RIDER' || r === 'MOTORIZADO' || r === 'REPARTIDOR') return 'RIDER';
      if (r === 'CUSTOMER' || r === 'CLIENTE') return 'CUSTOMER';
      return r;
    };

    const getRoleLabel = (role: string): string => {
      switch (role) {
        case 'SUPER_ADMIN': return 'Super Administrador';
        case 'MERCHANT_OWNER': return 'Dueño de Comercio';
        case 'MERCHANT_MANAGER': return 'Encargado de Sucursal';
        case 'MERCHANT_KITCHEN': return 'Cocina / Caja';
        case 'MERCHANT_DISPATCH': return 'Despacho';
        case 'RIDER': return 'Motorizado / Repartidor';
        case 'CUSTOMER': return 'Cliente';
        default: return role;
      }
    };

    // 1. Usuarios registrados en Supabase Auth (Clientes App Móvil, Web, etc.)
    try {
      const { data: authData } = await client.auth.admin.listUsers({ page: 1, perPage: 1000 });
      if (authData?.users && authData.users.length > 0) {
        authData.users.forEach(u => {
          const rawRole = u.user_metadata?.role || (u.email?.includes('admin@pidetelo') ? 'SUPER_ADMIN' : 'CUSTOMER');
          const role = normalizeRole(rawRole);
          const name = u.user_metadata?.full_name || u.user_metadata?.name || (u.email ? u.email.split('@')[0] : 'Usuario Pídetelo');
          const phone = u.user_metadata?.phone || u.phone || 'N/A';
          const email = u.email || 'N/A';
          const emailKey = email.toLowerCase().trim();

          usersMap.set(emailKey, {
            id: u.id,
            name,
            email,
            phone,
            role,
            roleLabel: getRoleLabel(role),
            tenantName: role === 'CUSTOMER' ? 'Cliente Final' : (role === 'RIDER' ? 'Flota Global' : (role === 'SUPER_ADMIN' ? 'Pídetelo HQ' : 'Comercio')),
            branchName: role === 'CUSTOMER' ? 'App Móvil / Web' : 'Sede Principal',
            isActive: !u.banned_until,
            createdAt: u.created_at || new Date().toISOString()
          });
        });
      }
    } catch (_) {}

    // 2. Tabla Profiles (Extensión de perfiles en Supabase)
    try {
      const { data: profiles } = await client
        .from('profiles')
        .select('*, tenants(name), branches(name)')
        .order('created_at', { ascending: false });

      if (profiles && profiles.length > 0) {
        profiles.forEach((p: any) => {
          const email = (p.email || '').toLowerCase().trim();
          const emailKey = email || p.id;
          const role = normalizeRole(p.role || 'CUSTOMER');
          const existing = usersMap.get(emailKey);
          const tName = Array.isArray(p.tenants) ? p.tenants[0]?.name : p.tenants?.name;
          const bName = Array.isArray(p.branches) ? p.branches[0]?.name : p.branches?.name;

          usersMap.set(emailKey, {
            id: p.id || existing?.id,
            name: p.full_name || p.name || existing?.name || (email ? email.split('@')[0] : 'Usuario Pídetelo'),
            email: p.email || existing?.email || 'N/A',
            phone: p.phone || existing?.phone || 'N/A',
            role: role !== 'CUSTOMER' ? role : (existing?.role || 'CUSTOMER'),
            roleLabel: getRoleLabel(role !== 'CUSTOMER' ? role : (existing?.role || 'CUSTOMER')),
            tenantName: tName || existing?.tenantName || (role === 'CUSTOMER' ? 'Cliente Final' : (role === 'RIDER' ? 'Flota Global' : 'Comercio')),
            branchName: bName || existing?.branchName || (role === 'CUSTOMER' ? 'App Móvil / Web' : 'Sede Principal'),
            isActive: p.is_active ?? existing?.isActive ?? true,
            createdAt: p.created_at || existing?.createdAt || new Date().toISOString()
          });
        });
      }
    } catch (_) {}

    // 3. Dueños y Colaboradores de Comercio (store_collaborators)
    try {
      const { data: collaborators } = await client
        .from('store_collaborators')
        .select('*, tenants(name), branches(name)')
        .order('created_at', { ascending: false });

      if (collaborators && collaborators.length > 0) {
        collaborators.forEach((c: any) => {
          const email = (c.email || '').toLowerCase().trim();
          const emailKey = email || c.id;
          const role = normalizeRole(c.role || 'MERCHANT_OWNER');
          const existing = usersMap.get(emailKey);
          const tName = Array.isArray(c.tenants) ? c.tenants[0]?.name : c.tenants?.name;
          const bName = Array.isArray(c.branches) ? c.branches[0]?.name : c.branches?.name;

          usersMap.set(emailKey, {
            id: c.id || existing?.id,
            name: c.name || existing?.name,
            email: c.email || existing?.email,
            phone: c.phone || existing?.phone || 'N/A',
            role,
            roleLabel: getRoleLabel(role),
            tenantName: tName || existing?.tenantName || 'Comercio',
            branchName: bName || existing?.branchName || 'Todas las Sedes',
            isActive: c.is_active ?? true,
            createdAt: c.created_at || existing?.createdAt || new Date().toISOString()
          });
        });
      }
    } catch (_) {}

    // 4. Motorizados / Riders
    try {
      let riderQuery = await client
        .from('riders')
        .select('id, user_id, name, email, phone, national_id, status, vehicle_type, vehicle_plate, vehicle_model, created_at, is_certified, verification_status, verification_score, ai_verification_report, verification_notes, id_document_url, selfie_url, tenants(name), branches(name)')
        .order('created_at', { ascending: false });

      if (riderQuery.error && /ai_verification_report|verification_notes|verification_score/i.test(riderQuery.error.message)) {
        riderQuery = await client
          .from('riders')
          .select('id, user_id, name, email, phone, national_id, status, vehicle_type, vehicle_plate, vehicle_model, created_at, is_certified, verification_status, id_document_url, selfie_url, tenants(name), branches(name)')
          .order('created_at', { ascending: false }) as any;
      }

      const riders = riderQuery.data;
      const riderErr = riderQuery.error;

      if (riderErr) {
        console.error('[UsersService] Error consultando riders:', riderErr.message);
      } else if (riders && riders.length > 0) {
        riders.forEach((r: any) => {
          const email = (r.email || '').toLowerCase().trim();
          const emailKey = email || r.id;
          const existing = usersMap.get(emailKey);
          const vehicle = r.vehicle_plate ? `${r.vehicle_type || 'Moto'} (${r.vehicle_plate})` : (r.vehicle_type || 'Flota Motorizados');
          const tName = Array.isArray(r.tenants) ? r.tenants[0]?.name : r.tenants?.name;

          usersMap.set(emailKey, {
            id: r.id,
            userId: r.user_id || existing?.id,
            name: r.name || existing?.name,
            email: r.email || existing?.email,
            phone: r.phone || existing?.phone || 'N/A',
            nationalId: r.national_id || '',
            role: 'RIDER',
            roleLabel: 'Motorizado / Repartidor',
            tenantName: tName || (r.is_independent ? 'Rider Independiente' : 'Flota Global Pídetelo'),
            branchName: vehicle,
            isActive: r.status !== 'inactive' && r.status !== 'disabled',
            isCertified: r.is_certified ?? false,
            verificationStatus: r.verification_status || 'pending',
            verificationScore: r.verification_score ?? null,
            aiVerificationReport: r.ai_verification_report ?? null,
            verificationNotes: r.verification_notes ?? null,
            idDocumentUrl: r.id_document_url || null,
            selfieUrl: r.selfie_url || null,
            createdAt: r.created_at || existing?.createdAt || new Date().toISOString()
          });
        });
      }
    } catch (e) {
      console.error('[UsersService] Excepción en query riders:', e);
    }

    const allUsers = Array.from(usersMap.values());
    allUsers.sort((a, b) => new Date(b.createdAt).getTime() - new Date(a.createdAt).getTime());
    return allUsers;
  }

  async create(tenantId: string, payload: CreateStoreUserDto) {
    const name = payload.name?.trim();
    const email = payload.email?.toLowerCase().trim();
    if (!name || !email) {
      throw new InternalServerErrorException('Nombre y correo electrónico son obligatorios');
    }

    // Validar límite de usuarios adicionales según el plan de suscripción del comercio
    if (payload.role !== 'MERCHANT_OWNER') {
      await this.plansService.checkLimit(tenantId, 'user');
    }
    if (payload.password) {
      const pass = payload.password;
      const specialRegex = new RegExp('[!@#$%^&*(),.?":{}|<>_\-+=[\]\\\/~`]');
      if (pass.length < 8 || !/[A-Z]/.test(pass) || !specialRegex.test(pass)) {
        throw new BadRequestException('La contraseña debe tener al menos 8 caracteres, incluir al menos una letra mayúscula y un carácter especial (*, ., @, etc).');
      }
    }

    // 1. Verificar si el correo pertenece al Super Administrador de la plataforma
    if (email === 'jorge@pidetelo.com') {
      throw new ConflictException(
        `El correo '${email}' pertenece a la cuenta de Super Administrador de la plataforma y no puede ser usado para usuarios de comercio.`
      );
    }

    // 2. Verificar si el correo ya existe en cualquier comercio (local storage)
    for (const existing of this.localUsers.values()) {
      if (existing.email?.toLowerCase() === email) {
        const isSameTenant = existing.tenant_id === tenantId;
        const locationDesc = isSameTenant ? 'este comercio' : 'otro comercio de la plataforma';
        throw new ConflictException(
          `El correo '${email}' ya se encuentra registrado en el sistema (${locationDesc} con el rol ${existing.role || 'colaborador'}). Por favor utiliza un correo diferente.`
        );
      }
    }

    // 3. Verificar si el correo ya está registrado en la flota de repartidores/motorizados
    try {
      const ridersPath = path.resolve(process.cwd(), 'data', 'riders_storage.json');
      if (fs.existsSync(ridersPath)) {
        const ridersList = JSON.parse(fs.readFileSync(ridersPath, 'utf-8'));
        if (Array.isArray(ridersList)) {
          const riderMatch = ridersList.find(r => r.email?.toLowerCase() === email);
          if (riderMatch) {
            throw new ConflictException(
              `El correo '${email}' ya se encuentra registrado en la plataforma como repartidor/motorizado (${riderMatch.name}). Por favor utiliza un correo diferente.`
            );
          }
        }
      }
    } catch (e) {
      if (e instanceof ConflictException) throw e;
    }

    // 4. Verificar en Supabase (store_collaborators y profiles)
    try {
      const { data: dbCollab } = await this.supabase.getClient()
        .from('store_collaborators')
        .select('id, name, email, role, tenant_id')
        .eq('email', email)
        .maybeSingle();

      if (dbCollab) {
        const isSameTenant = dbCollab.tenant_id === tenantId;
        throw new ConflictException(
          `El correo '${email}' ya está registrado en la base de datos (${isSameTenant ? 'en este comercio' : 'en otro comercio'} con el rol ${dbCollab.role}).`
        );
      }

      const { data: dbProfile } = await this.supabase.getClient()
        .from('profiles')
        .select('id, full_name, email, role')
        .eq('email', email)
        .maybeSingle();

      if (dbProfile) {
        throw new ConflictException(
          `El correo '${email}' ya está registrado en la base de datos central como ${dbProfile.role || 'usuario del sistema'}.`
        );
      }
    } catch (e) {
      if (e instanceof ConflictException) throw e;
    }

    // Registrar cuenta en Supabase Auth (auth.users)
    let authUserId: string | null = null;
    try {
      const adminAuth = (this.supabase.getClient().auth as any)?.admin;
      if (adminAuth && typeof adminAuth.createUser === 'function') {
        const { data: adminData } = await adminAuth.createUser({
          email: email,
          password: payload.password || '123456',
          email_confirm: true,
          user_metadata: {
            full_name: name,
            role: payload.role || 'MERCHANT_MANAGER',
            tenant_id: tenantId
          }
        });
        if (adminData?.user) authUserId = adminData.user.id;
      }
    } catch (_) {}

    if (!authUserId) {
      try {
        const { data: suData } = await this.supabase.getClient().auth.signUp({
          email: email,
          password: payload.password || '123456',
          options: {
            data: {
              full_name: name,
              role: payload.role || 'MERCHANT_MANAGER',
              tenant_id: tenantId
            }
          }
        });
        if (suData?.user) authUserId = suData.user.id;
      } catch (e) {
        console.warn('[UsersService] Error registrando en Supabase Auth:', e);
      }
    }

    const id = authUserId || randomUUID();
    let branchId = payload.branch_id && payload.branch_id !== 'all' ? payload.branch_id : null;
    let branchName = payload.branch_name || (branchId ? 'Sucursal Asignada' : 'Sede Principal');

    if (!branchId && tenantId) {
      try {
        const { data: mainB } = await this.supabase.getClient().from('branches').select('id, name').eq('company_id', tenantId).eq('is_main', true).maybeSingle();
        if (mainB?.id) {
          branchId = mainB.id;
          branchName = mainB.name;
        }
      } catch (_) {}
    } else if (branchId) {
      try {
        const { data: bData } = await this.supabase.getClient().from('branches').select('name').eq('id', branchId).single();
        if (bData?.name) branchName = bData.name;
      } catch (_) {}
    }

    const newUser = {
      id,
      tenant_id: tenantId,
      branch_id: branchId,
      branch_name: branchName,
      name,
      email,
      phone: payload.phone?.trim() || '',
      role: payload.role || 'MERCHANT_MANAGER',
      password: payload.password || '123456',
      avatar_url: payload.avatar_url || `https://images.unsplash.com/photo-${Math.floor(Math.random() * 50) + 1500000000000}?w=150&auto=format&fit=crop&q=80`,
      is_active: true,
      created_at: new Date().toISOString(),
      updated_at: new Date().toISOString()
    };

    this.localUsers.set(id, newUser);
    this.saveToDisk();

    // Replicar a profiles si existe authUserId
    if (authUserId) {
      try {
        await this.supabase.getClient().from('profiles').upsert({
          id: authUserId,
          tenant_id: tenantId,
          full_name: name,
          email: email,
          phone: newUser.phone,
          role: newUser.role,
          is_active: true,
          updated_at: new Date().toISOString()
        });
      } catch (pErr) {
        console.warn('[UsersService] Error replicando a profiles:', pErr);
      }
    }

    // Replicar a store_collaborators
    try {
      await this.supabase.getClient().from('store_collaborators').upsert({
        id: newUser.id,
        tenant_id: newUser.tenant_id,
        branch_id: newUser.branch_id,
        name: newUser.name,
        email: newUser.email,
        phone: newUser.phone,
        role: newUser.role,
        password_hash: newUser.password,
        avatar_url: newUser.avatar_url,
        is_active: newUser.is_active
      });
    } catch (_) {}

    // Si el rol creado es RIDER, sincronizar también inmediatamente a public.riders
    if (newUser.role === 'RIDER') {
      try {
        const plate = `MOTO-${(newUser.name || 'RIDER').substring(0, 4).toUpperCase()}-${Math.floor(100 + Math.random() * 900)}`;
        await this.supabase.getClient().from('riders').upsert({
          id: newUser.id,
          user_id: authUserId || newUser.id,
          tenant_id: newUser.tenant_id || null,
          branch_id: newUser.branch_id || null,
          name: newUser.name,
          email: newUser.email,
          phone: newUser.phone,
          vehicle_type: 'moto',
          vehicle_plate: plate,
          vehicle_model: 'Motocicleta Estándar',
          status: 'available',
          is_certified: true,
          verification_status: 'verified',
          verification_score: 100,
          is_independent: !newUser.tenant_id
        });
        console.log(`[UsersService] ✅ Usuario RIDER ${newUser.email} replicado a la tabla riders.`);
      } catch (rErr) {
        console.warn('[UsersService] Error replicando RIDER a riders:', rErr);
      }
    }

    return newUser;
  }

  async update(id: string, payload: Partial<CreateStoreUserDto & { is_active?: boolean }>) {
    const user = this.localUsers.get(id);
    if (!user) {
      throw new NotFoundException(`Usuario con id '${id}' no encontrado`);
    }

    if (payload.name !== undefined) user.name = payload.name.trim();
    if (payload.phone !== undefined) user.phone = payload.phone.trim();
    if (payload.role !== undefined) user.role = payload.role;
    if (payload.is_active !== undefined) user.is_active = payload.is_active;
    if (payload.password !== undefined && payload.password.trim()) {
      user.password = payload.password.trim();
    }

    if (payload.branch_id !== undefined) {
      const bId = payload.branch_id && payload.branch_id !== 'all' ? payload.branch_id : null;
      user.branch_id = bId;
      if (bId) {
        try {
          const { data: bData } = await this.supabase.getClient().from('branches').select('name').eq('id', bId).single();
          user.branch_name = bData?.name || payload.branch_name || 'Sucursal Asignada';
        } catch (_) {
          user.branch_name = payload.branch_name || 'Sucursal Asignada';
        }
      } else {
        user.branch_name = 'Todas las Sedes (Acceso Global)';
      }
    }

    user.updated_at = new Date().toISOString();
    this.localUsers.set(id, user);
    this.saveToDisk();

    // Replicar a Supabase
    try {
      const updateData: any = {
        name: user.name,
        phone: user.phone,
        role: user.role,
        branch_id: user.branch_id,
        is_active: user.is_active,
        updated_at: user.updated_at
      };
      if (payload.password !== undefined && payload.password.trim()) {
        updateData.password_hash = payload.password.trim();
      }
      await this.supabase.getClient().from('store_collaborators').update(updateData).eq('id', id);
    } catch (_) {}

    return user;
  }

  async delete(id: string) {
    const user = this.localUsers.get(id);
    if (!user) {
      throw new NotFoundException(`Usuario con id '${id}' no encontrado`);
    }

    this.localUsers.delete(id);
    this.saveToDisk();

    try {
      await this.supabase.getClient().from('store_collaborators').delete().eq('id', id);
    } catch (_) {}

    return { success: true, message: 'Usuario eliminado correctamente' };
  }

  async deletePlatformUser(id: string, email?: string) {
    const client = this.supabase.getClient();
    const cleanId = id?.trim();
    let resolvedEmail = email?.toLowerCase().trim() || '';

    const candidateIds = new Set<string>();
    const authIdsToDelete = new Set<string>();
    const riderRowIds = new Set<string>();
    const isUuid = (val?: string) =>
      !!val && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(val);

    if (cleanId) {
      candidateIds.add(cleanId);
      if (isUuid(cleanId)) authIdsToDelete.add(cleanId);
    }

    // 1. Resolver todos los IDs relacionados (riders.id, riders.user_id, profiles.id, collaborators.id) y el email real antes de borrar filas
    try {
      if (cleanId) {
        const { data: riderById } = await client
          .from('riders')
          .select('id, user_id, email')
          .or(`id.eq.${cleanId},user_id.eq.${cleanId}`);
        for (const r of riderById || []) {
          if (r.id) { candidateIds.add(r.id); riderRowIds.add(r.id); }
          if (r.user_id) { candidateIds.add(r.user_id); authIdsToDelete.add(r.user_id); }
          if (!resolvedEmail && r.email) resolvedEmail = String(r.email).toLowerCase().trim();
        }

        const { data: profileById } = await client
          .from('profiles')
          .select('id, email')
          .eq('id', cleanId)
          .maybeSingle();
        if (profileById) {
          if (profileById.id) { candidateIds.add(profileById.id); authIdsToDelete.add(profileById.id); }
          if (!resolvedEmail && profileById.email) resolvedEmail = String(profileById.email).toLowerCase().trim();
        }

        const { data: collabById } = await client
          .from('store_collaborators')
          .select('id, email')
          .eq('id', cleanId)
          .maybeSingle();
        if (collabById) {
          if (collabById.id) candidateIds.add(collabById.id);
          if (!resolvedEmail && collabById.email) resolvedEmail = String(collabById.email).toLowerCase().trim();
        }
      }

      if (resolvedEmail) {
        const { data: ridersByEmail } = await client
          .from('riders')
          .select('id, user_id')
          .eq('email', resolvedEmail);
        for (const r of ridersByEmail || []) {
          if (r.id) { candidateIds.add(r.id); riderRowIds.add(r.id); }
          if (r.user_id) { candidateIds.add(r.user_id); authIdsToDelete.add(r.user_id); }
        }

        const { data: profilesByEmail } = await client
          .from('profiles')
          .select('id')
          .eq('email', resolvedEmail);
        for (const p of profilesByEmail || []) {
          if (p.id) { candidateIds.add(p.id); authIdsToDelete.add(p.id); }
        }

        const { data: collabsByEmail } = await client
          .from('store_collaborators')
          .select('id')
          .eq('email', resolvedEmail);
        for (const c of collabsByEmail || []) {
          if (c.id) candidateIds.add(c.id);
        }

        // Buscar en Supabase Auth por email (paginado)
        let page = 1;
        while (true) {
          const { data: authPage, error: listErr } = await client.auth.admin.listUsers({ page, perPage: 1000 });
          if (listErr || !authPage?.users?.length) break;
          for (const u of authPage.users) {
            if (u.email?.toLowerCase().trim() === resolvedEmail) {
              authIdsToDelete.add(u.id);
              candidateIds.add(u.id);
            }
          }
          if (authPage.users.length < 1000) break;
          page++;
        }
      }
    } catch (e: any) {
      console.warn('[UsersService] Error resolviendo IDs previos al borrado:', e?.message || e);
    }

    // 2. Limpiar cachés locales (localUsers, riders_storage.json, push tokens)
    for (const cid of candidateIds) {
      this.localUsers.delete(cid);
      this.removeLocalRiderRecord(cid, resolvedEmail);
      this.removePushTokensForUser(cid);
    }
    if (resolvedEmail) {
      this.removeLocalRiderRecord(cleanId || '', resolvedEmail);
      for (const [k, u] of this.localUsers.entries()) {
        if (u.email?.toLowerCase().trim() === resolvedEmail) {
          this.localUsers.delete(k);
        }
      }
    }
    this.saveToDisk();

    // 3. Eliminar registros dependientes en BD ANTES de borrar de Supabase Auth (evita bloqueos por FK)
    for (const rId of riderRowIds) {
      try { await client.from('orders').update({ rider_id: null }).eq('rider_id', rId); } catch (_) {}
    }

    for (const cid of candidateIds) {
      try { await client.from('riders').delete().eq('id', cid); } catch (_) {}
      try { await client.from('riders').delete().eq('user_id', cid); } catch (_) {}
      try { await client.from('store_collaborators').delete().eq('id', cid); } catch (_) {}
      try { await client.from('customer_favorites').delete().eq('user_id', cid); } catch (_) {}
      try { await client.from('customer_carts').delete().eq('user_id', cid); } catch (_) {}
      try { await client.from('customer_profiles').delete().eq('id', cid); } catch (_) {}
      try { await client.from('profiles').delete().eq('id', cid); } catch (_) {}
    }

    if (resolvedEmail) {
      try { await client.from('riders').delete().eq('email', resolvedEmail); } catch (_) {}
      try { await client.from('store_collaborators').delete().eq('email', resolvedEmail); } catch (_) {}
      try { await client.from('customer_carts').delete().eq('user_email', resolvedEmail); } catch (_) {}
      try { await client.from('customer_profiles').delete().eq('email', resolvedEmail); } catch (_) {}
      try { await client.from('profiles').delete().eq('email', resolvedEmail); } catch (_) {}
    }

    // 4. Eliminar definitivamente de Supabase Authentication
    const deletedAuthIds: string[] = [];
    for (const authId of authIdsToDelete) {
      try {
        const { error: delAuthErr } = await client.auth.admin.deleteUser(authId);
        if (delAuthErr) {
          const msg = delAuthErr.message || '';
          if (!/not found/i.test(msg)) {
            console.error(`[UsersService] Error en auth.admin.deleteUser(${authId}):`, msg);
          }
        } else {
          deletedAuthIds.push(authId);
        }
      } catch (e: any) {
        console.error(`[UsersService] Excepción en auth.admin.deleteUser(${authId}):`, e?.message || e);
      }
    }

    return {
      success: true,
      deletedAuthIds,
      message: 'Usuario purgado y eliminado correctamente de toda la plataforma',
    };
  }

  async togglePlatformUserActive(id: string, email: string | undefined, isActive: boolean) {
    const cleanEmail = email?.toLowerCase().trim();

    const local = id ? this.localUsers.get(id) : null;
    if (local) {
      local.is_active = isActive;
      this.localUsers.set(id, local);
    }
    if (cleanEmail) {
      for (const [k, u] of this.localUsers.entries()) {
        if (u.email?.toLowerCase() === cleanEmail) {
          u.is_active = isActive;
          this.localUsers.set(k, u);
        }
      }
    }
    this.saveToDisk();

    const client = this.supabase.getClient();
    try {
      if (id) {
        await client.auth.admin.updateUserById(id, {
          ban_duration: isActive ? 'none' : '876000h',
          user_metadata: { is_active: isActive }
        });
      }
    } catch (_) {}
    try {
      if (id) await client.from('profiles').update({ is_active: isActive }).eq('id', id);
      if (cleanEmail) await client.from('profiles').update({ is_active: isActive }).eq('email', cleanEmail);
    } catch (_) {}
    try {
      if (id) await client.from('store_collaborators').update({ is_active: isActive }).eq('id', id);
      if (cleanEmail) await client.from('store_collaborators').update({ is_active: isActive }).eq('email', cleanEmail);
    } catch (_) {}
    try {
      if (id) await client.from('riders').update({ status: isActive ? 'available' : 'offline' }).eq('id', id);
      if (cleanEmail) await client.from('riders').update({ status: isActive ? 'available' : 'offline' }).eq('email', cleanEmail);
    } catch (_) {}

    return { success: true, isActive, message: isActive ? 'Usuario reactivado correctamente' : 'Usuario desactivado' };
  }

  async login(email: string, password?: string) {
    const cleanEmail = email?.toLowerCase().trim();
    if (!cleanEmail) {
      throw new NotFoundException('Correo requerido');
    }

    if (this.bruteForce) {
      this.bruteForce.checkLocked(cleanEmail);
    }

    let user: any = null;

    // 0. Super Administrador oficial (acceso inmediato desde local storage sin esperar a la base de datos externa)
    if (cleanEmail === 'jorge@pidetelo.com') {
      user = Array.from(this.localUsers.values()).find(
        u => u.email?.toLowerCase() === cleanEmail
      );
    }

    const withTimeout = <T>(promise: PromiseLike<T>, ms = 2000): Promise<T> => {
      return Promise.race([
        Promise.resolve(promise),
        new Promise<T>((_, reject) => setTimeout(() => reject(new Error('Supabase query timeout')), ms))
      ]);
    };

    // 1. Consultar base de datos central (store_collaborators)
    if (!user) {
      try {
        const { data } = await withTimeout(
          this.supabase.getClient()
            .from('store_collaborators')
            .select('*')
            .eq('email', cleanEmail)
            .maybeSingle()
        );

        if (data) {
          user = {
            id: data.id,
            tenant_id: data.tenant_id,
            tenant_name: '',
            branch_id: data.branch_id,
            branch_name: data.branch_id ? 'Sucursal Asignada' : 'Todas las Sedes (Acceso Global)',
            name: data.name,
            email: data.email,
            phone: data.phone,
            role: data.role,
            avatar_url: data.avatar_url,
            is_active: data.is_active,
            password: data.password_hash
          };
        }
      } catch (_) {}
    }

    // 2. Si no está en store_collaborators, consultar tenants directamente (dueño del comercio)
    if (!user) {
      try {
        const { data: tData } = await withTimeout(
          this.supabase.getClient()
            .from('tenants')
            .select('*')
            .eq('email', cleanEmail)
            .maybeSingle()
        );

        if (tData) {
          user = {
            id: tData.id,
            tenant_id: tData.id,
            tenant_name: tData.name,
            branch_id: null,
            branch_name: 'Todas las Sedes (Acceso Global)',
            name: tData.name,
            email: tData.email,
            phone: tData.phone || tData.whatsapp_number,
            role: 'MERCHANT_OWNER',
            avatar_url: tData.logo_url,
            is_active: tData.is_active !== false,
            password: '123456'
          };
        }
      } catch (_) {}
    }

    // 3. Consultar profiles (donde se encuentran SUPER_ADMIN, etc.)
    if (!user) {
      try {
        const { data: pData } = await withTimeout(
          this.supabase.getClient()
            .from('profiles')
            .select('*')
            .eq('email', cleanEmail)
            .maybeSingle()
        );

        if (pData) {
          user = {
            id: pData.id,
            tenant_id: pData.tenant_id,
            tenant_name: '',
            branch_id: pData.branch_id || null,
            branch_name: 'Acceso Global',
            name: pData.full_name,
            email: pData.email,
            phone: pData.phone,
            role: pData.role,
            avatar_url: pData.avatar_url,
            is_active: pData.is_active !== false,
            password: '123456'
          };
        }
      } catch (_) {}
    }

    // 4. Respaldo en memoria local (usuarios guardados localmente)
    if (!user) {
      user = Array.from(this.localUsers.values()).find(
        u => u.email?.toLowerCase() === cleanEmail
      );
    }

    if (!user) {
      if (this.bruteForce) {
        const warning = this.bruteForce.recordFailedAttempt(cleanEmail);
        throw new UnauthorizedException(warning);
      }
      throw new NotFoundException('Usuario no encontrado');
    }

    if (user.is_active === false) {
      throw new UnauthorizedException('Tu cuenta se encuentra desactivada por la administración de Pídetelo. Por favor contacta a soporte.');
    }

    // Item 16: Si el comercio está desactivado, suspender acceso a sus colaboradores
    if (user.tenant_id && user.role !== 'SUPER_ADMIN') {
      try {
        let tenantActive = true;
        const metadataFile = path.resolve(process.cwd(), 'data', 'tenants_metadata.json');
        if (fs.existsSync(metadataFile)) {
          const tenantsMeta = JSON.parse(fs.readFileSync(metadataFile, 'utf-8'));
          if (tenantsMeta[user.tenant_id]) {
            const tm = tenantsMeta[user.tenant_id];
            if (tm.is_active === false || tm.is_paused === true || tm.status === 'inactive' || tm.status === 'paused') {
              tenantActive = false;
            }
          }
        }
        if (tenantActive) {
          const { data: tenantRow } = await this.supabase.getClient()
            .from('tenants')
            .select('is_active')
            .eq('id', user.tenant_id)
            .maybeSingle();
          if (tenantRow && (tenantRow.is_active === false || (tenantRow as any).status === 'inactive' || (tenantRow as any).status === 'paused')) {
            tenantActive = false;
          }
        }
        if (!tenantActive) {
          throw new UnauthorizedException('El comercio asociado a esta cuenta se encuentra pausado o desactivado temporalmente. El acceso administrativo y de repartidores a este comercio está bloqueado.');
        }
      } catch (err: any) {
        if (err instanceof UnauthorizedException) throw err;
      }
    }

    const expectedPass = user.password || user.password_hash || '123456';
    let passwordValid = Boolean(password && expectedPass === password);
    if (!passwordValid && password) {
      const supaAuth = await this.supabase.verifyUserCredentials(cleanEmail, password);
      if (supaAuth) {
        passwordValid = true;
      }
    }
    if (!passwordValid) {
      if (this.bruteForce) {
        const warning = this.bruteForce.recordFailedAttempt(cleanEmail);
        throw new UnauthorizedException(warning);
      }
      throw new UnauthorizedException('El correo o la contraseña son incorrectos. Por favor, verifica tus datos.');
    }

    if (this.bruteForce) {
      this.bruteForce.recordSuccessfulLogin(cleanEmail);
    }

    const accessToken = this.jwtAuth
      ? this.jwtAuth.signToken({
          sub: user.id,
          email: user.email || cleanEmail,
          role: user.role || 'MERCHANT_OWNER',
          tenantId: user.tenant_id || user.tenantId || null,
          branchId: user.branch_id || user.branchId || null,
        })
      : undefined;

    return { ...user, accessToken };
  }

  getRegistrationChallenge() {
    if (!this.antiBot) {
      throw new InternalServerErrorException('Servicio de verificación humana no disponible.');
    }
    return this.antiBot.issueChallenge();
  }

  async registerCustomer(payload: {
    email: string;
    password: string;
    name: string;
    phone?: string;
    challengeToken?: string;
    challengeAnswer?: string;
    website?: string;
    honeypot?: string;
    clientIp?: string;
  }) {
    const cleanEmail = (payload.email || '').toLowerCase().trim();
    const cleanName = (payload.name || '').trim() || (cleanEmail ? cleanEmail.split('@')[0] : 'Cliente');
    const cleanPhone = (payload.phone || '').trim();
    const clientIp = payload.clientIp || 'unknown';

    if (!cleanEmail || !payload.password) {
      throw new BadRequestException('Email y contraseña son obligatorios');
    }

    this.antiBot?.verifyRegistrationSubmission({
      clientIp,
      email: cleanEmail,
      password: payload.password,
      name: cleanName,
      phone: cleanPhone,
      challengeToken: payload.challengeToken,
      challengeAnswer: payload.challengeAnswer,
      website: payload.website,
      honeypot: payload.honeypot,
    });

    const client = this.supabase.getClient();

    // Aislamiento estricto entre apps: impedir que un correo de Rider se registre como Cliente
    try {
      const [{ data: riderRow }, { data: profRow }] = await Promise.all([
        client.from('riders').select('id').ilike('email', cleanEmail).maybeSingle(),
        client.from('profiles').select('id, role').ilike('email', cleanEmail).maybeSingle(),
      ]);

      if (riderRow || String(profRow?.role || '').toUpperCase() === 'RIDER') {
        throw new BadRequestException(
          'Este correo electrónico ya está registrado en Pídetelo Repartidor. Debes usar un correo diferente para registrarte como cliente.',
        );
      }

      if (profRow) {
        throw new BadRequestException(
          'Este correo electrónico ya se encuentra registrado en Pídetelo. Por favor inicia sesión o usa otro correo.',
        );
      }
    } catch (roleErr) {
      if (roleErr instanceof BadRequestException) throw roleErr;
    }

    const { data, error } = await client.auth.admin.createUser({
      email: cleanEmail,
      password: payload.password,
      email_confirm: true,
      user_metadata: {
        full_name: cleanName,
        phone: cleanPhone,
        role: 'CUSTOMER'
      }
    });

    if (error) {
      if (error.message?.toLowerCase().includes('already')) {
        throw new BadRequestException('Este correo electrónico ya se encuentra registrado');
      }
      throw new BadRequestException(error.message);
    }

    this.antiBot?.recordSuccessfulRegistration(clientIp);

    if (data?.user?.id) {
      try {
        await client.from('profiles').upsert({
          id: data.user.id,
          full_name: cleanName,
          email: cleanEmail,
          phone: cleanPhone,
          role: 'CUSTOMER',
          is_active: true,
          updated_at: new Date().toISOString(),
        });
      } catch (_) {}
    }

    return {
      success: true,
      user: data.user
    };
  }

  async getUserFavorites(userId: string) {
    const cleanUserId = (userId || '').trim();
    if (!cleanUserId) {
      return { favorites: [] };
    }

    const client = this.supabase.getClient();
    const collected = new Set<string>();

    // 1. Tabla normalizada customer_favorites (si existe)
    try {
      const { data: favRows, error } = await client
        .from('customer_favorites')
        .select('tenant_id, tenant_slug')
        .eq('user_id', cleanUserId);
      if (!error && Array.isArray(favRows)) {
        for (const r of favRows) {
          if (r?.tenant_id) collected.add(String(r.tenant_id).trim());
          if (r?.tenant_slug) collected.add(String(r.tenant_slug).trim().toLowerCase());
        }
      }
    } catch (_) {}

    // 2. Metadatos en customer_carts
    try {
      const { data: cartRow } = await client
        .from('customer_carts')
        .select('metadata')
        .eq('user_id', cleanUserId)
        .maybeSingle();
      const rawFavs = cartRow?.metadata?.favorite_store_ids;
      if (Array.isArray(rawFavs)) {
        for (const item of rawFavs) {
          const val = String(item || '').trim();
          if (val) collected.add(val);
        }
      }
    } catch (_) {}

    // 3. user_metadata en Supabase Auth
    try {
      const { data: authData } = await client.auth.admin.getUserById(cleanUserId);
      const rawMetaFavs = authData?.user?.user_metadata?.favorite_store_ids;
      if (Array.isArray(rawMetaFavs)) {
        for (const item of rawMetaFavs) {
          const val = String(item || '').trim();
          if (val) collected.add(val);
        }
      }
    } catch (_) {}

    return { favorites: Array.from(collected) };
  }

  async saveUserFavorites(userId: string, favorites: string[], email?: string) {
    const cleanUserId = (userId || '').trim();
    if (!cleanUserId) {
      throw new BadRequestException('El ID de usuario es obligatorio');
    }

    const uuidRegex = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
    const seen = new Set<string>();
    const cleanList: string[] = [];
    for (const raw of favorites || []) {
      const trimmed = String(raw || '').trim();
      if (!trimmed) continue;
      const normKey = uuidRegex.test(trimmed) ? trimmed.toLowerCase() : trimmed.toLowerCase();
      if (!seen.has(normKey)) {
        seen.add(normKey);
        cleanList.push(uuidRegex.test(trimmed) ? trimmed : normKey);
      }
    }

    const client = this.supabase.getClient();

    // 1. Sincronizar con tabla normalizada customer_favorites (si está migrada)
    try {
      const { data: allTenants } = await client.from('tenants').select('id, slug');
      const tenantById = new Map<string, { id: string; slug: string }>();
      const tenantBySlug = new Map<string, { id: string; slug: string }>();
      for (const t of allTenants || []) {
        if (t?.id) tenantById.set(String(t.id).toLowerCase(), { id: String(t.id), slug: String(t.slug || '').toLowerCase() });
        if (t?.slug) tenantBySlug.set(String(t.slug).toLowerCase(), { id: String(t.id), slug: String(t.slug).toLowerCase() });
      }

      const resolvedTenants = new Map<string, { user_id: string; tenant_id: string; tenant_slug: string }>();
      for (const val of cleanList) {
        const match = tenantById.get(val.toLowerCase()) || tenantBySlug.get(val.toLowerCase());
        if (match) {
          resolvedTenants.set(match.id, {
            user_id: cleanUserId,
            tenant_id: match.id,
            tenant_slug: match.slug,
          });
        }
      }

      const { error: delErr } = await client
        .from('customer_favorites')
        .delete()
        .eq('user_id', cleanUserId);

      if (!delErr && resolvedTenants.size > 0) {
        await client
          .from('customer_favorites')
          .upsert(Array.from(resolvedTenants.values()), { onConflict: 'user_id,tenant_id' });
      }
    } catch (_) {}

    // 2. Read-merge-upsert en customer_carts.metadata (preservando saved_addresses, etc.)
    try {
      const { data: existingCart } = await client
        .from('customer_carts')
        .select('metadata, user_email')
        .eq('user_id', cleanUserId)
        .maybeSingle();

      const existingMeta =
        existingCart?.metadata && typeof existingCart.metadata === 'object'
          ? { ...existingCart.metadata }
          : {};

      const mergedMeta = {
        ...existingMeta,
        favorite_store_ids: cleanList,
      };

      await client
        .from('customer_carts')
        .upsert(
          {
            user_id: cleanUserId,
            user_email: (email || existingCart?.user_email || null) as string | null,
            metadata: mergedMeta,
            updated_at: new Date().toISOString(),
          },
          { onConflict: 'user_id' },
        );
    } catch (_) {}

    // 3. Guardar también en auth.users user_metadata
    try {
      const { data: authData } = await client.auth.admin.getUserById(cleanUserId);
      if (authData?.user) {
        const existingUserMeta =
          authData.user.user_metadata && typeof authData.user.user_metadata === 'object'
            ? authData.user.user_metadata
            : {};
        await client.auth.admin.updateUserById(cleanUserId, {
          user_metadata: {
            ...existingUserMeta,
            favorite_store_ids: cleanList,
          },
        });
      }
    } catch (_) {}

    return {
      success: true,
      favorites: cleanList,
    };
  }

  private removeLocalRiderRecord(userId: string, email?: string): void {
    try {
      const ridersPath = path.resolve(process.cwd(), 'data', 'riders_storage.json');
      if (!fs.existsSync(ridersPath)) return;
      const raw = fs.readFileSync(ridersPath, 'utf-8');
      const list = JSON.parse(raw);
      if (!Array.isArray(list)) return;
      const cleanId = String(userId || '').trim().toLowerCase();
      const cleanEmail = String(email || '').trim().toLowerCase();
      const filtered = list.filter((r: any) => {
        const rid = String(r?.id || '').trim().toLowerCase();
        const rUid = String(r?.user_id || '').trim().toLowerCase();
        const rEmail = String(r?.email || '').trim().toLowerCase();
        if (cleanId && (rid === cleanId || rUid === cleanId)) return false;
        if (cleanEmail && rEmail === cleanEmail) return false;
        return true;
      });
      if (filtered.length !== list.length) {
        fs.writeFileSync(ridersPath, JSON.stringify(filtered, null, 2), 'utf-8');
      }
    } catch (err) {
      console.warn('[UsersService] Error limpiando riders_storage.json del usuario eliminado:', err);
    }
  }

  private removePushTokensForUser(userId: string): void {
    try {
      const tokensPath = path.join(process.cwd(), 'data', 'push_tokens.json');
      if (!fs.existsSync(tokensPath)) return;
      const raw = fs.readFileSync(tokensPath, 'utf-8');
      const list = JSON.parse(raw);
      if (!Array.isArray(list)) return;
      const cleanId = String(userId).trim().toLowerCase();
      const filtered = list.filter((r: any) => String(r?.userId || '').trim().toLowerCase() !== cleanId);
      if (filtered.length !== list.length) {
        fs.writeFileSync(tokensPath, JSON.stringify(filtered, null, 2), 'utf-8');
      }
    } catch (err) {
      console.warn('[UsersService] Error limpiando tokens FCM del usuario eliminado:', err);
    }
  }

  async deleteCustomerAccount(params: { accessToken?: string; email?: string; password?: string }) {
    const client = this.supabase.getClient();
    const rawToken = params.accessToken?.replace(/^Bearer\s+/i, '').trim() || '';
    const cleanEmailInput = params.email?.trim().toLowerCase() || '';
    const passwordInput = params.password || '';

    let verifiedId = '';
    let verifiedEmail = '';
    let role = '';

    // 1. Verificar identidad con JWT de sesión o con correo + contraseña
    if (rawToken) {
      try {
        const { data, error } = await client.auth.getUser(rawToken);
        if (!error && data?.user?.id) {
          verifiedId = data.user.id;
          verifiedEmail = (data.user.email || cleanEmailInput).toLowerCase().trim();
          role = String(data.user.user_metadata?.['role'] || '').toUpperCase();
        }
      } catch (_) {}
    }

    if (!verifiedId && cleanEmailInput && passwordInput) {
      const verified = await this.supabase.verifyUserCredentials(cleanEmailInput, passwordInput);
      if (!verified) {
        throw new UnauthorizedException('Credenciales inválidas. Verifica tu correo y contraseña.');
      }
      verifiedId = verified.id;
      verifiedEmail = verified.email;
      try {
        const { data: authUser } = await client.auth.admin.getUserById(verifiedId);
        role = String(authUser?.user?.user_metadata?.['role'] || '').toUpperCase();
      } catch (_) {}
    }

    if (!verifiedId) {
      throw new UnauthorizedException(
        'Debes iniciar sesión o ingresar tu correo y contraseña para eliminar la cuenta.',
      );
    }

    // 2. Proteger cuentas administrativas
    if (verifiedEmail === 'jorge@pidetelo.com' || role === 'SUPER_ADMIN') {
      throw new BadRequestException('Las cuentas administrativas no pueden eliminarse por esta vía.');
    }

    console.log(`[UsersService] Iniciando eliminación definitiva de cuenta: id=${verifiedId}, email=${verifiedEmail || 'N/A'}`);

    // 3. Purga completa de datos personales del usuario en Supabase y disco local
    try {
      await client.from('customer_favorites').delete().eq('user_id', verifiedId);
    } catch (_) {}

    try {
      await client.from('customer_carts').delete().eq('user_id', verifiedId);
      if (verifiedEmail) {
        await client.from('customer_carts').delete().eq('user_email', verifiedEmail);
      }
    } catch (_) {}

    try {
      await client.from('customer_profiles').delete().eq('id', verifiedId);
      if (verifiedEmail) {
        await client.from('customer_profiles').delete().eq('email', verifiedEmail);
      }
    } catch (_) {}

    try {
      await client.from('profiles').delete().eq('id', verifiedId);
      if (verifiedEmail) {
        await client.from('profiles').delete().eq('email', verifiedEmail);
      }
    } catch (_) {}

    try {
      await client.from('riders').delete().eq('user_id', verifiedId);
      await client.from('riders').delete().eq('id', verifiedId);
      if (verifiedEmail) {
        await client.from('riders').delete().eq('email', verifiedEmail);
      }
    } catch (_) {}

    this.removeLocalRiderRecord(verifiedId, verifiedEmail);
    this.removePushTokensForUser(verifiedId);

    this.localUsers.delete(verifiedId);
    if (verifiedEmail) {
      for (const [k, u] of this.localUsers.entries()) {
        if (u.email?.toLowerCase() === verifiedEmail) {
          this.localUsers.delete(k);
        }
      }
    }
    this.saveToDisk();

    // 4. Eliminación definitiva en Supabase Auth (crítico)
    const { error: delAuthErr } = await client.auth.admin.deleteUser(verifiedId);
    if (delAuthErr) {
      console.error(`[UsersService] Error en auth.admin.deleteUser(${verifiedId}):`, delAuthErr.message);
      let stillExists = true;
      try {
        const { data: checkAfterErr } = await client.auth.admin.getUserById(verifiedId);
        stillExists = Boolean(checkAfterErr?.user?.id);
      } catch (_) {}

      if (stillExists) {
        throw new InternalServerErrorException(
          `No se pudo eliminar la cuenta en Supabase Auth: ${delAuthErr.message}`,
        );
      }
    }

    // 5. Verificación posterior obligatoria en Supabase Auth
    try {
      const { data: verifyGone } = await client.auth.admin.getUserById(verifiedId);
      if (verifyGone?.user?.id) {
        console.error(`[UsersService] Verificación fallida: usuario ${verifiedId} sigue activo en Auth.`);
        throw new InternalServerErrorException(
          'La cuenta no pudo eliminarse completamente del servidor de autenticación.',
        );
      }
    } catch (verifyErr: any) {
      if (verifyErr instanceof InternalServerErrorException) {
        throw verifyErr;
      }
    }

    console.log(`[UsersService] Cuenta eliminada y verificada correctamente: id=${verifiedId}`);

    return {
      success: true,
      deletedUserId: verifiedId,
      message: 'Tu cuenta y todos tus datos personales han sido eliminados permanentemente.',
    };
  }

  async requestAccountDeletion(payload: { email: string; reason?: string }) {
    const cleanEmail = String(payload?.email || '').trim().toLowerCase();
    if (!cleanEmail || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(cleanEmail)) {
      throw new BadRequestException('Ingresa un correo electrónico válido.');
    }

    const requestId = `del_${randomUUID().slice(0, 8)}`;
    const record = {
      id: requestId,
      email: cleanEmail,
      reason: String(payload?.reason || '').trim().slice(0, 500),
      requestedAt: new Date().toISOString(),
      status: 'pending',
    };

    try {
      const requestsPath = path.resolve(process.cwd(), 'data', 'account_deletion_requests.json');
      const dir = path.dirname(requestsPath);
      if (!fs.existsSync(dir)) fs.mkdirSync(dir, { recursive: true });
      let list: any[] = [];
      if (fs.existsSync(requestsPath)) {
        try {
          const parsed = JSON.parse(fs.readFileSync(requestsPath, 'utf-8'));
          if (Array.isArray(parsed)) list = parsed;
        } catch (_) {}
      }
      list.push(record);
      fs.writeFileSync(requestsPath, JSON.stringify(list, null, 2), 'utf-8');
    } catch (err) {
      console.warn('[UsersService] Error guardando account_deletion_requests.json:', err);
    }

    return {
      success: true,
      requestId,
      message:
        'Solicitud registrada correctamente. Procesaremos la eliminación definitiva de tu cuenta en menos de 48 horas hábiles.',
    };
  }
}
