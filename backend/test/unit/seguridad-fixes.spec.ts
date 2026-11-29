import { Controller, Get, INestApplication } from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import { JwtService } from '@nestjs/jwt';
import { Test } from '@nestjs/testing';
import { getRepositoryToken } from '@nestjs/typeorm';
import { ThrottlerModule } from '@nestjs/throttler';
import request from 'supertest';
import { configureApp } from '../../src/app.setup';
import { V3AuthGuard } from '../../src/common/guards/v3-auth.guard';
import { V2AuthGuard } from '../../src/modules/autos-v2/v2-auth.guard';
import { ipSinPuerto } from '../../src/common/guards/login-throttler.guard';
import { enmascararSecreto } from '../../src/common/rentafacil-api-key';
import { AuthDemoController } from '../../src/modules/autos/auth-demo.controller';
import { User } from '../../src/modules/autos/entities/user.entity';
import { ClientesController } from '../../src/modules/clientes/clientes.controller';
import { createHash } from 'crypto';
import { ofuscarClientId, ReservasV3Controller } from '../../src/modules/autos-v3/autos-v3.controllers';
import { ReservasV2Controller } from '../../src/modules/autos-v2/autos-v2.controllers';

/** Fixes de docs/SEGURIDAD_AUDITORIA.md (D02, D04, D05, S02, I01). */
const SECRETO = 'secreto-de-prueba-seguridad';
const jwt = new JwtService({ secret: SECRETO });
const reflector = new Reflector();
const bearer = (role: string) => `Bearer ${jwt.sign({ sub: `${role}@test.ec`, role, scopes: [] })}`;
const ctx = (handler: Function, cls: Function, headers: Record<string, string>) =>
  ({ switchToHttp: () => ({ getRequest: () => ({ headers, originalUrl: '/api/v3/test' }) }), getHandler: () => handler, getClass: () => cls }) as any;
const estado = (fn: () => unknown): number => { try { fn(); return 200; } catch (e: any) { return e.getStatus(); } };

describe('D04: GET /api/v3/clientes restringido por rol', () => {
  const guard = new V3AuthGuard(jwt, reflector);
  const buscar = ClientesController.prototype.buscar;
  const crear = ClientesController.prototype.crear;

  it('CLIENTE -> 403 en GET; ADMIN, MANTENIMIENTO y B2B (X-API-Key) -> pasan', () => {
    expect(estado(() => guard.canActivate(ctx(buscar, ClientesController, { authorization: bearer('client') })))).toBe(403);
    expect(estado(() => guard.canActivate(ctx(buscar, ClientesController, { authorization: bearer('admin') })))).toBe(200);
    expect(estado(() => guard.canActivate(ctx(buscar, ClientesController, { authorization: bearer('mechanic') })))).toBe(200);
    expect(estado(() => guard.canActivate(ctx(buscar, ClientesController, { 'x-api-key': process.env.RENTAFACIL_API_KEY! })))).toBe(200);
  });

  it('POST /clientes: CLIENTE -> 403; ADMIN y B2B (X-API-Key del Booking) -> pasan', () => {
    expect(estado(() => guard.canActivate(ctx(crear, ClientesController, { authorization: bearer('client') })))).toBe(403);
    expect(estado(() => guard.canActivate(ctx(crear, ClientesController, { authorization: bearer('admin') })))).toBe(200);
    expect(estado(() => guard.canActivate(ctx(crear, ClientesController, { 'x-api-key': process.env.RENTAFACIL_API_KEY! })))).toBe(200);
  });
});

describe('D05: el tecnico no cancela reservas', () => {
  it('v3 cancel: MANTENIMIENTO -> 403; CLIENTE, ADMIN y B2B -> pasan', () => {
    const guard = new V3AuthGuard(jwt, reflector);
    const h = ReservasV3Controller.prototype.cancelar;
    expect(estado(() => guard.canActivate(ctx(h, ReservasV3Controller, { authorization: bearer('mechanic') })))).toBe(403);
    for (const r of ['client', 'admin']) expect(estado(() => guard.canActivate(ctx(h, ReservasV3Controller, { authorization: bearer(r) })))).toBe(200);
    expect(estado(() => guard.canActivate(ctx(h, ReservasV3Controller, { 'x-api-key': process.env.RENTAFACIL_API_KEY! })))).toBe(200);
  });

  it('v2 cancel: MANTENIMIENTO -> 403; CLIENTE y ADMIN -> pasan', () => {
    const guard = new V2AuthGuard(jwt, reflector);
    const h = ReservasV2Controller.prototype.cancelar;
    expect(estado(() => guard.canActivate(ctx(h, ReservasV2Controller, { authorization: bearer('mechanic') })))).toBe(403);
    for (const r of ['client', 'admin']) expect(estado(() => guard.canActivate(ctx(h, ReservasV2Controller, { authorization: bearer(r) })))).toBe(200);
  });
});

@Controller('api/v3/test-error')
class ErrorV3Controller {
  @Get() boom() { throw new Error('invalid byte sequence for encoding "UTF8": 0x00'); }
}
@Controller('test-error')
class ErrorV1Controller {
  @Get() boom() { throw new Error('relation "db_identity.users" does not exist'); }
}

describe('D02 + I01: /api/v1/auth/token (throttler, byte nulo) y 500 generico', () => {
  let app: INestApplication;

  beforeAll(async () => {
    const usuarios = { createQueryBuilder: () => ({ addSelect: () => ({ where: () => ({ getOne: async () => null }) }) }) };
    const mod = await Test.createTestingModule({
      imports: [ThrottlerModule.forRoot([{ name: 'auth', ttl: 60_000, limit: 10 }, { name: 'default', ttl: 60_000, limit: 100 }])],
      controllers: [AuthDemoController, ErrorV3Controller, ErrorV1Controller],
      providers: [{ provide: JwtService, useValue: jwt }, { provide: getRepositoryToken(User), useValue: usuarios }],
    }).compile();
    app = mod.createNestApplication({ logger: false });
    configureApp(app);
    await app.init();
  });
  afterAll(() => app.close());

  it('email con \\u0000 -> 400 VALIDATION_FAILED (nunca 500 con el mensaje de PostgreSQL)', async () => {
    const r = await request(app.getHttpServer()).post('/api/v1/auth/token').send({ email: 'a\u0000b@x.ec', password: 'x' });
    expect(r.status).toBe(400);
    expect(JSON.stringify(r.body)).not.toMatch(/byte sequence/);
  });

  it('10 intentos fallidos -> 401; el 11vo -> 429 (el intento del test anterior cuenta: 1 + 9 + 1)', async () => {
    const srv = app.getHttpServer();
    for (let i = 0; i < 9; i++) expect((await request(srv).post('/api/v1/auth/token').send({ email: 'x@x.ec', password: 'mala' })).status).toBe(401);
    const r = await request(srv).post('/api/v1/auth/token').set('X-Correlation-Id', 'corr-429').send({ email: 'x@x.ec', password: 'mala' });
    expect(r.status).toBe(429);
    expect(r.headers['retry-after']).toBe('60');
    expect(r.headers['content-type']).toMatch(/application\/problem\+json/);
    expect(r.body).toMatchObject({
      type: 'https://rentafacil.ec/errors/rate-limit', title: 'Too Many Requests', status: 429,
      detail: 'Too many authentication attempts. Try again in 60 seconds.', code: 'RATE_LIMIT_EXCEEDED',
      correlation_id: 'corr-429', instance: '/api/v1/auth/token',
    });
    expect(new Date(r.body.timestamp).toString()).not.toBe('Invalid Date');
  });

  it('error no controlado en v3 -> 500 con detalle generico + correlation_id', async () => {
    const r = await request(app.getHttpServer()).get('/api/v3/test-error').set('X-Correlation-Id', 'corr-500-test');
    expect(r.status).toBe(500);
    expect(JSON.stringify(r.body)).not.toMatch(/byte sequence/);
    expect(r.body.detail).toBe('An internal error occurred');
    expect(r.body.correlation_id).toBe('corr-500-test');
  });

  it('error no controlado en v1 -> 500 con detalle generico (sin nombres de tablas)', async () => {
    const r = await request(app.getHttpServer()).get('/api/v1/test-error');
    expect(r.status).toBe(500);
    expect(r.body.detail).toBe('An internal error occurred');
    expect(JSON.stringify(r.body)).not.toMatch(/db_identity/);
  });
});

describe('Utilidades de los fixes', () => {
  it('ipSinPuerto quita el puerto que agrega el proxy de Azure', () => {
    expect(ipSinPuerto('181.198.10.20:53122')).toBe('181.198.10.20');
    expect(ipSinPuerto('[2800:370::1]:443')).toBe('2800:370::1');
    expect(ipSinPuerto('2800:370::1')).toBe('2800:370::1');
    expect(ipSinPuerto('10.0.0.1')).toBe('10.0.0.1');
  });

  it('D08: /autos/eventos ofusca client_id (SHA-256, 12 hex) sin tocar el resto del CloudEvent', () => {
    const e = { specversion: '1.0', type: 'x', id: 'evt-1', correlation_id: 'c-1', data: { pnr: 'RFX', client_id: '79cf0e5f-b651-47df-b913-7a1b4dcc9a72' } };
    const o = ofuscarClientId(e);
    expect(o.data.client_id).toBe(createHash('sha256').update(e.data.client_id).digest('hex').slice(0, 12));
    expect(o.data.client_id).toMatch(/^[0-9a-f]{12}$/);
    expect({ ...o, data: { ...o.data, client_id: undefined } }).toEqual({ ...e, data: { ...e.data, client_id: undefined } });
    expect(e.data.client_id).toBe('79cf0e5f-b651-47df-b913-7a1b4dcc9a72'); // no muta el original
    expect(ofuscarClientId({ id: 'evt-2', data: { auto_id: 'VEH-1' } })).toEqual({ id: 'evt-2', data: { auto_id: 'VEH-1' } });
  });

  it('S02: enmascararSecreto nunca devuelve la clave completa', () => {
    const k = 'a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8a9b0c1d2e3f4';
    expect(enmascararSecreto(k)).toBe('a1b2***e3f4');
    expect(enmascararSecreto(k)).not.toContain(k.slice(4, -4));
    expect(enmascararSecreto('')).toBe('NOT_SET');
    expect(enmascararSecreto('corta')).toBe('***');
  });
});
