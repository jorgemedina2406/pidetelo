import { Injectable, Logger, UnauthorizedException } from '@nestjs/common';
import * as crypto from 'crypto';
import { SupabaseService } from '../../supabase/supabase.service.js';

export interface AuthUserPayload {
  sub: string;
  email: string;
  role: string;
  tenantId?: string | null;
  branchId?: string | null;
  exp?: number;
}

@Injectable()
export class JwtAuthService {
  private readonly logger = new Logger(JwtAuthService.name);
  private readonly secret: string;

  constructor(private readonly supabase: SupabaseService) {
    const envSecret = process.env.JWT_SECRET;
    if (!envSecret) {
      this.logger.warn(
        'JWT_SECRET no configurado en .env; usando secreto derivado temporal. Configura JWT_SECRET en producción.',
      );
      const fallbackBase =
        process.env.SUPABASE_SERVICE_ROLE_KEY ||
        process.env.SUPABASE_KEY ||
        'pidetelo-dev-secret-change-me';
      this.secret = crypto
        .createHash('sha256')
        .update(`pidetelo-jwt:${fallbackBase}`)
        .digest('hex');
    } else {
      this.secret = envSecret;
    }
  }

  private base64UrlEncode(input: Buffer | string): string {
    return Buffer.from(input)
      .toString('base64')
      .replace(/=/g, '')
      .replace(/\+/g, '-')
      .replace(/\//g, '_');
  }

  private base64UrlDecode(input: string): Buffer {
    const pad = 4 - (input.length % 4);
    const padded = pad < 4 ? input + '='.repeat(pad) : input;
    return Buffer.from(padded.replace(/-/g, '+').replace(/_/g, '/'), 'base64');
  }

  signToken(
    payload: Omit<AuthUserPayload, 'exp'>,
    expiresInSec = 86400,
  ): string {
    const header = this.base64UrlEncode(
      JSON.stringify({ alg: 'HS256', typ: 'JWT' }),
    );
    const fullPayload: AuthUserPayload = {
      ...payload,
      exp: Math.floor(Date.now() / 1000) + expiresInSec,
    };
    const body = this.base64UrlEncode(JSON.stringify(fullPayload));
    const signingInput = `${header}.${body}`;
    const signature = this.base64UrlEncode(
      crypto.createHmac('sha256', this.secret).update(signingInput).digest(),
    );
    return `${signingInput}.${signature}`;
  }

  async verifyToken(token: string): Promise<AuthUserPayload> {
    if (!token || typeof token !== 'string') {
      throw new UnauthorizedException('Token de autenticación requerido.');
    }

    const parts = token.split('.');
    if (parts.length !== 3) {
      throw new UnauthorizedException('Formato de token inválido.');
    }

    // 1. Intentar verificar token HS256 firmado por este backend
    const [headerB64, bodyB64, sigB64] = parts;
    const expectedSig = this.base64UrlEncode(
      crypto
        .createHmac('sha256', this.secret)
        .update(`${headerB64}.${bodyB64}`)
        .digest(),
    );

    const sigBuf = Buffer.from(sigB64);
    const expectedBuf = Buffer.from(expectedSig);
    if (
      sigBuf.length === expectedBuf.length &&
      crypto.timingSafeEqual(sigBuf, expectedBuf)
    ) {
      let decoded: AuthUserPayload;
      try {
        decoded = JSON.parse(this.base64UrlDecode(bodyB64).toString('utf8'));
      } catch {
        throw new UnauthorizedException('Token corrupto.');
      }
      if (decoded.exp && decoded.exp < Math.floor(Date.now() / 1000)) {
        throw new UnauthorizedException('Tu sesión ha expirado. Inicia sesión nuevamente.');
      }
      if (!decoded.sub || !decoded.role) {
        throw new UnauthorizedException('Token sin identidad válida.');
      }
      return decoded;
    }

    // 2. Respaldo: verificar JWT emitido directamente por Supabase Auth
    try {
      const { data, error } = await this.supabase.getClient().auth.getUser(token);
      if (error || !data?.user?.id) {
        throw new UnauthorizedException('Sesión inválida o expirada.');
      }
      const email = (data.user.email || '').toLowerCase().trim();
      const userId = data.user.id;

      // Resolver rol real desde BD (nunca confiar en metadata editable del cliente si existe fila en BD)
      const client = this.supabase.getClient();

      const { data: profile } = await client
        .from('profiles')
        .select('id, role, tenant_id, branch_id, is_active')
        .eq('id', userId)
        .maybeSingle();

      if (profile) {
        if (profile.is_active === false) {
          throw new UnauthorizedException('Usuario desactivado.');
        }
        return {
          sub: profile.id,
          email,
          role: profile.role || 'CUSTOMER',
          tenantId: profile.tenant_id || null,
          branchId: profile.branch_id || null,
        };
      }

      if (email) {
        const { data: collab } = await client
          .from('store_collaborators')
          .select('id, role, tenant_id, branch_id, is_active')
          .eq('email', email)
          .maybeSingle();
        if (collab) {
          if (collab.is_active === false) {
            throw new UnauthorizedException('Colaborador desactivado.');
          }
          return {
            sub: collab.id,
            email,
            role: collab.role || 'MERCHANT_MANAGER',
            tenantId: collab.tenant_id || null,
            branchId: collab.branch_id || null,
          };
        }

        const { data: rider } = await client
          .from('riders')
          .select('id, tenant_id, branch_id')
          .or(`user_id.eq.${userId},email.eq.${email}`)
          .maybeSingle();
        if (rider) {
          return {
            sub: rider.id,
            email,
            role: 'RIDER',
            tenantId: rider.tenant_id || null,
            branchId: rider.branch_id || null,
          };
        }
      }

      return {
        sub: userId,
        email,
        role: 'CUSTOMER',
        tenantId: null,
        branchId: null,
      };
    } catch (err) {
      if (err instanceof UnauthorizedException) throw err;
      throw new UnauthorizedException('No se pudo validar el token de sesión.');
    }
  }
}
