import { computed } from '@angular/core';
import { signalStore, withState, withComputed, withMethods, patchState } from '@ngrx/signals';
import { AppUser, Permission, ROLE_PERMISSIONS_PRESETS, UserRole } from '../models/user.model';

export interface AuthState {
  currentUser: AppUser | null;
  accessToken: string | null;
  isAuthenticated: boolean;
  rolePermissions: Record<UserRole, Permission[]>;
}

function getInitialUser(): AppUser | null {
  if (typeof window !== 'undefined') {
    const raw = localStorage.getItem('pidetelo_user');
    if (raw) {
      try {
        return JSON.parse(raw);
      } catch {
        // ignore
      }
    }
  }
  return null;
}

function getInitialToken(): string | null {
  if (typeof window !== 'undefined') {
    return localStorage.getItem('pidetelo_token');
  }
  return null;
}

const initialUser = getInitialUser();
const initialToken = getInitialToken();

const initialState: AuthState = {
  currentUser: initialUser,
  accessToken: initialToken,
  isAuthenticated: Boolean(initialUser && (initialUser.role === 'CUSTOMER' || initialToken)),
  rolePermissions: { ...ROLE_PERMISSIONS_PRESETS }
};

export const AuthStore = signalStore(
  { providedIn: 'root' },
  withState(initialState),
  withComputed((store) => {
    const isSuperAdmin = computed(() => store.currentUser()?.role === 'SUPER_ADMIN');
    const isMerchant = computed(() => {
      const r = store.currentUser()?.role;
      return r === 'MERCHANT_OWNER' || r === 'MERCHANT_MANAGER' || r === 'MERCHANT_DISPATCH' || r === 'MERCHANT_KITCHEN';
    });
    const isRider = computed(() => store.currentUser()?.role === 'RIDER');
    const isCustomer = computed(() => store.currentUser()?.role === 'CUSTOMER');

    return {
      isSuperAdmin,
      isMerchant,
      isRider,
      isCustomer
    };
  }),
  withMethods((store) => ({
    login(user: AppUser & { accessToken?: string }, token?: string): void {
      const resolvedToken = token || user?.accessToken || null;
      const cleanUser = { ...user } as any;
      delete cleanUser.accessToken;
      delete cleanUser.password;
      delete cleanUser.password_hash;

      if (typeof window !== 'undefined') {
        localStorage.setItem('pidetelo_user', JSON.stringify(cleanUser));
        if (resolvedToken) {
          localStorage.setItem('pidetelo_token', resolvedToken);
        }
      }
      patchState(store, {
        currentUser: cleanUser,
        accessToken: resolvedToken || store.accessToken(),
        isAuthenticated: true
      });
    },

    loginAsRider(rider: { id: string; name: string; email?: string; phone?: string; vehiclePlate?: string; vehicleType?: string; vehicleModel?: string; tenantId?: string; nationalId?: string; avatarUrl?: string; paymentAccounts?: any[]; accessToken?: string }, token?: string): void {
      const cleanName = rider.name || 'Repartidor';
      const email = rider.email || `${cleanName.toLowerCase().replace(/[^a-z0-9]/g, '.')}@pidetelo.app`;
      const perms = store.rolePermissions()['RIDER'] || ROLE_PERMISSIONS_PRESETS.RIDER;
      const user: AppUser = {
        id: rider.id,
        name: cleanName,
        email: email,
        phone: rider.phone || '',
        role: 'RIDER',
        tenantId: rider.tenantId || '',
        tenantName: (rider as any).tenantName || 'Red Delivery',
        permissions: [...perms],
        avatarUrl: rider.avatarUrl || 'https://images.unsplash.com/photo-1500648767791-00dcc994a43e?w=150&auto=format&fit=crop&q=80',
        isActive: true,
        vehiclePlate: rider.vehiclePlate || '',
        vehicleType: (rider.vehicleType as any) || 'moto',
        vehicleModel: rider.vehicleModel,
        nationalId: rider.nationalId,
        paymentAccounts: rider.paymentAccounts || []
      };
      const resolvedToken = token || rider.accessToken || null;
      if (typeof window !== 'undefined') {
        localStorage.setItem('pidetelo_user', JSON.stringify(user));
        if (resolvedToken) {
          localStorage.setItem('pidetelo_token', resolvedToken);
        }
      }
      patchState(store, {
        currentUser: user,
        accessToken: resolvedToken || store.accessToken(),
        isAuthenticated: true
      });
    },

    loginAsCustomer(customer: { id?: string; name: string; email: string; phone?: string }): void {
      const user: AppUser = {
        id: customer.id || `cust_${Date.now()}`,
        name: customer.name,
        email: customer.email,
        phone: customer.phone || '',
        role: 'CUSTOMER',
        permissions: [...ROLE_PERMISSIONS_PRESETS.CUSTOMER],
        isActive: true
      };
      if (typeof window !== 'undefined') {
        localStorage.setItem('pidetelo_user', JSON.stringify(user));
      }
      patchState(store, { currentUser: user, isAuthenticated: true });
    },

    logout(): void {
      if (typeof window !== 'undefined') {
        localStorage.removeItem('pidetelo_user');
        localStorage.removeItem('pidetelo_token');
      }
      patchState(store, { currentUser: null, accessToken: null, isAuthenticated: false });
    },

    hasPermission(permission: Permission): boolean {
      const user = store.currentUser();
      if (!user) return false;
      if (user.role === 'SUPER_ADMIN') return true;
      return user.permissions.includes(permission);
    },

    toggleRolePermission(role: UserRole, permission: Permission): void {
      const currentPerms = store.rolePermissions()[role] || [];
      const updated = currentPerms.includes(permission)
        ? currentPerms.filter(p => p !== permission)
        : [...currentPerms, permission];

      const newMatrix = {
        ...store.rolePermissions(),
        [role]: updated
      };

      patchState(store, { rolePermissions: newMatrix });

      // If current user is of that role, update their active permissions immediately
      if (store.currentUser()?.role === role) {
        patchState(store, {
          currentUser: {
            ...store.currentUser()!,
            permissions: updated
          }
        });
      }
    }
  }))
);
