import express from 'express';
import request from 'supertest';
import { JwtService } from '@nestjs/jwt';
import { apiKeyV3Middleware, credencialV3, DETALLE_MISSING_API_KEY } from '../../src/common/rentafacil-api-key';
import { V3AuthGuard } from '../../src/common/guards/v3-auth.guard';
import { captura, lineasCapturadas } from '../../src/common/app-logger';

/**
 * Ajuste final 4 — fix del error reportado por el Booking:
 * "Envie la cabecera Authorization: Bearer <JWT> (POST /api/v1/auth/token) o X-API-Key."
 * Orden de validacion en /api/v3: 1ro X-API-Key, 2do JWT del panel web. /api/v1 y /api/v2 no se tocan.
 */
const CLAVE = process.env.RENTAFACIL_API_KEY!;
const jwt = new JwtService({ secret: 'secreto-de-prueba' });

const app = express();
app.use(apiKeyV3Middleware);
app.all('*', (_req, res) => { res.json({ ok: true }); });

const guard = new V3AuthGuard(jwt, { getAllAndOverride: () => undefined } as any);
const ctxGuard = (headers: Record<string, string>, originalUrl = '/api/v3/admin/vehicles/opciones') =>
  ({ switchToHttp: () => ({ getRequest: () => ({ headers, originalUrl }) }), getHandler: () => null, getClass: () => null }) as any;

describe('Fix auth Booking: middleware /api/v3', () => {
  beforeEach(() => captura(true));
  afterEach(() => captura(false));

  it.each([
    ['x-api-key (minusculas)', 'x-api-key', CLAVE],
    ['X-API-KEY (mayusculas)', 'X-API-KEY', CLAVE],
    ['X-API-Key con espacios', 'X-API-Key', `   ${CLAVE}  `],
  ])('%s -> acepta', async (_n, header, valor) => {
    const r = await request(app).get('/api/v3/autos/orders').set(header, valor);
    expect(r.status).toBe(200);
  });

  it('X-API-Key valida SIN JWT (caso del Booking) -> acepta y loguea "X-API-Key valida -> OK"', async () => {
    expect((await request(app).post('/api/v3/autos/orders/create').set('X-API-Key', CLAVE).send({})).status).toBe(200);
    expect(lineasCapturadas().some((l) => /\[AUTH\] .* X-API-Key valida -> OK/.test(l))).toBe(true);
  });

  it('la API key enviada como Authorization: Bearer <clave> o ApiKey <clave> tambien se acepta', async () => {
    expect((await request(app).get('/api/v3/autos/orders').set('Authorization', `Bearer ${CLAVE}`)).status).toBe(200);
    expect((await request(app).get('/api/v3/autos/orders').set('Authorization', `ApiKey ${CLAVE}`)).status).toBe(200);
    expect(credencialV3({ headers: { authorization: `Bearer ${CLAVE}` } } as any)).toEqual({ apiKey: CLAVE, jwt: false });
  });

  it('sin ningun header de auth -> 401 ProblemDetails con mensaje claro + [AUTH-DEBUG] con los nombres de cabeceras', async () => {
    const r = await request(app).get('/api/v3/autos/orders').set('X-Correlation-Id', 'dbg-1');
    expect(r.status).toBe(401);
    expect(r.body).toMatchObject({
      type: 'https://rentafacil.ec/errors/unauthorized', title: 'Unauthorized', status: 401,
      detail: DETALLE_MISSING_API_KEY, code: 'MISSING_API_KEY',
    });
    const debug = lineasCapturadas().find((l) => l.includes('[AUTH-DEBUG] Headers recibidos:'));
    expect(debug).toMatch(/x-correlation-id/);
  });

  it('X-API-Key incorrecta -> 401 y el log muestra solo los primeros 8 caracteres', async () => {
    const r = await request(app).get('/api/v3/autos/orders').set('X-API-Key', 'clave-mala-123456');
    expect(r.status).toBe(401);
    expect(lineasCapturadas().some((l) => l.includes('X-API-Key invalida: clave-ma...') && !l.includes('clave-mala-123456'))).toBe(true);
  });

  it.each([
    ['post', '/api/v1/auth/token'], ['get', '/api/v1/orders'], ['get', '/api/v1/admin/orders'],
    ['get', '/api/v2/autos/orders'], ['post', '/api/v2/autos/orders/RF1/cancel'], ['post', '/api/v2/autos/search'],
  ])('el middleware NO se aplica a %s %s', async (metodo, ruta) => {
    expect((await (request(app) as any)[metodo](ruta)).status).toBe(200);
  });
});

describe('Fix auth Booking: V3AuthGuard (rutas /api/v3 fuera del middleware)', () => {
  it('sin credenciales -> 401 MISSING_API_KEY con el mensaje nuevo (ya no el texto generico de JWT)', () => {
    try { guard.canActivate(ctxGuard({})); fail('debio lanzar'); } catch (e: any) {
      expect(e.getStatus()).toBe(401);
      expect(e.getResponse()).toMatchObject({ code: 'MISSING_API_KEY', detail: DETALLE_MISSING_API_KEY, type: 'https://rentafacil.ec/errors/unauthorized' });
    }
  });

  it('X-API-Key valida -> B2B; con espacios y en mayusculas tambien', () => {
    expect(guard.canActivate(ctxGuard({ 'x-api-key': ` ${CLAVE} ` }))).toBe(true);
  });

  it('JWT valido (login del admin) -> acepta con rol ADMIN', () => {
    const token = jwt.sign({ sub: 'admin@rentafacil.ec', role: 'admin', scopes: ['autos:webhooks'] });
    const req: any = { headers: { authorization: `Bearer ${token}` }, originalUrl: '/api/v3/autos/orders' };
    const ctx = { switchToHttp: () => ({ getRequest: () => req }), getHandler: () => null, getClass: () => null } as any;
    expect(guard.canActivate(ctx)).toBe(true);
    expect(req.authV2).toMatchObject({ rol: 'ADMIN', sub: 'admin@rentafacil.ec' });
  });

  it('si viene X-API-Key, decide la X-API-Key aunque tambien haya JWT', () => {
    const token = jwt.sign({ sub: 'admin@rentafacil.ec', role: 'admin' });
    expect(() => guard.canActivate(ctxGuard({ 'x-api-key': 'mala', authorization: `Bearer ${token}` }))).toThrow();
  });
});
