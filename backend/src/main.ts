import { NestFactory } from '@nestjs/core';
import { ValidationPipe, Logger } from '@nestjs/common';
import { SwaggerModule, DocumentBuilder } from '@nestjs/swagger';
import { json, urlencoded } from 'express';
import { AppModule } from './app.module.js';

async function bootstrap() {
  const logger = new Logger('Bootstrap');
  const app = await NestFactory.create(AppModule);
  const isProduction = process.env.NODE_ENV === 'production';

  // Ocultar cabecera X-Powered-By de Express y aplicar cabeceras de seguridad HTTP
  const httpAdapter = app.getHttpAdapter();
  const instance = httpAdapter.getInstance();
  if (typeof instance?.disable === 'function') {
    instance.disable('x-powered-by');
  }
  app.use((_req: any, res: any, next: () => void) => {
    res.setHeader('X-Content-Type-Options', 'nosniff');
    res.setHeader('X-Frame-Options', 'DENY');
    res.setHeader('Referrer-Policy', 'strict-origin-when-cross-origin');
    res.setHeader('Permissions-Policy', 'geolocation=(self), camera=(self)');
    next();
  });

  // Payload limits for image uploads
  app.use(json({ limit: '25mb' }));
  app.use(urlencoded({ extended: true, limit: '25mb' }));

  // 1. Enable CORS with explicit allowlist
  const envOrigins = (process.env.ALLOWED_ORIGINS || '')
    .split(',')
    .map((o) => o.trim())
    .filter(Boolean);
  const defaultProdOrigins = [
    'https://pidetelo.app',
    'https://www.pidetelo.app',
    'https://admin.pidetelo.app',
    'capacitor://localhost',
    'ionic://localhost',
  ];
  const allowedOrigins = new Set([...defaultProdOrigins, ...envOrigins]);

  app.enableCors({
    origin: (origin: string | undefined, callback: (err: Error | null, allow?: boolean) => void) => {
      // Apps móviles nativas / curl sin cabecera Origin
      if (!origin) return callback(null, true);
      if (allowedOrigins.has(origin)) return callback(null, true);
      if (!isProduction && /^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/i.test(origin)) {
        return callback(null, true);
      }
      return callback(new Error(`CORS bloqueado para origen: ${origin}`), false);
    },
    methods: 'GET,HEAD,PUT,PATCH,POST,DELETE,OPTIONS',
    credentials: true,
  });

  // 2. Global Validation Pipe
  app.useGlobalPipes(
    new ValidationPipe({
      whitelist: true,
      transform: true,
      forbidNonWhitelisted: false,
    }),
  );

  // 3. Swagger API Documentation (solo en desarrollo o si se habilita explícitamente)
  if (!isProduction || process.env.ENABLE_SWAGGER === 'true') {
    const config = new DocumentBuilder()
      .setTitle('Delivery Platform API')
      .setDescription('Backend REST API para plataforma Multi-Tenant de Delivery, Pedidos, Cocina y Telemetría GPS')
      .setVersion('1.0')
      .addBearerAuth()
      .addTag('Tenants', 'Gestión de comercios y restaurantes')
      .addTag('Products & Menu', 'Catálogo de productos y personalizadores')
      .addTag('Orders & Comandas', 'Creación y seguimiento de pedidos')
      .addTag('Riders & GPS Telemetry', 'Flota de repartidores y rastreo en vivo')
      .addTag('Database Seeding', 'Poblar base de datos con datos de prueba')
      .build();

    const document = SwaggerModule.createDocument(app, config);
    SwaggerModule.setup('api/docs', app, document);
    logger.log(`📚 Documentación Swagger habilitada en /api/docs`);
  }

  const port = process.env.PORT ?? 3000;
  await app.listen(port);

  logger.log(`🚀 Servidor Backend iniciado en: http://localhost:${port}`);
}

await bootstrap();
