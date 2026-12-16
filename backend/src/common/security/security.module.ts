import { Module, Global } from '@nestjs/common';
import { LoginBruteForceService } from './login-brute-force.service.js';
import { RateLimiterMiddleware } from './rate-limiter.middleware.js';
import { AntiBotService } from './anti-bot.service.js';
import { JwtAuthService } from './jwt-auth.service.js';
import { JwtAuthGuard, RolesGuard } from './auth.guard.js';

@Global()
@Module({
  providers: [
    LoginBruteForceService,
    RateLimiterMiddleware,
    AntiBotService,
    JwtAuthService,
    JwtAuthGuard,
    RolesGuard,
  ],
  exports: [
    LoginBruteForceService,
    RateLimiterMiddleware,
    AntiBotService,
    JwtAuthService,
    JwtAuthGuard,
    RolesGuard,
  ],
})
export class SecurityModule {}
