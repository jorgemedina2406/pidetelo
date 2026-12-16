import {
  CanActivate,
  ExecutionContext,
  ForbiddenException,
  Injectable,
  UnauthorizedException,
} from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import { JwtAuthService } from './jwt-auth.service.js';
import { ROLES_KEY } from './roles.decorator.js';

@Injectable()
export class JwtAuthGuard implements CanActivate {
  constructor(private readonly jwtAuth: JwtAuthService) {}

  async canActivate(context: ExecutionContext): Promise<boolean> {
    const req = context.switchToHttp().getRequest();
    const authHeader =
      (req?.headers?.authorization as string | undefined) ||
      (req?.headers?.Authorization as string | undefined);

    if (!authHeader || !authHeader.startsWith('Bearer ')) {
      throw new UnauthorizedException('Se requiere token Bearer de autenticación.');
    }

    const token = authHeader.slice(7).trim();
    const user = await this.jwtAuth.verifyToken(token);
    req.user = user;
    return true;
  }
}

@Injectable()
export class RolesGuard implements CanActivate {
  constructor(private readonly reflector: Reflector) {}

  canActivate(context: ExecutionContext): boolean {
    const requiredRoles = this.reflector.getAllAndOverride<string[]>(ROLES_KEY, [
      context.getHandler(),
      context.getClass(),
    ]);

    const req = context.switchToHttp().getRequest();
    const user = req?.user;
    if (!user) {
      throw new UnauthorizedException('Usuario no autenticado.');
    }

    if (requiredRoles && requiredRoles.length > 0 && !requiredRoles.includes(user.role)) {
      throw new ForbiddenException('No tienes permisos para ejecutar esta acción.');
    }

    // Protección multi-tenant (anti-IDOR): si no es SUPER_ADMIN, validar que no opere otro tenant
    if (user.role !== 'SUPER_ADMIN' && user.tenantId) {
      const paramTenantId = req?.params?.tenantId || req?.params?.companyId;
      if (paramTenantId && paramTenantId !== user.tenantId) {
        throw new ForbiddenException('Acceso denegado: no puedes gestionar otro comercio.');
      }

      // En TenantsController las rutas usan :id como tenantId
      const routePath = String(req?.route?.path || req?.originalUrl || '');
      if (
        (routePath.startsWith('/api/tenants/') || req?.baseUrl?.includes('/tenants')) &&
        req?.params?.id &&
        req.params.id !== user.tenantId
      ) {
        throw new ForbiddenException('Acceso denegado: no puedes modificar otro comercio.');
      }
    }

    return true;
  }
}
