import { randomBytes, timingSafeEqual } from 'crypto';
import { NextFunction, Request, Response } from 'express';
import { log } from './app-logger';
import { correlationIdDe } from './correlation';
import { claveConfigurada } from './http-saliente';

/**
 * RENTAFACIL_API_KEY: la X-API-Key que el Booking Central usa para llamar a RentaFacil (/api/v3).
 * No confundir con BOOKING_API_KEY (la que RentaFacil usa para llamar al Booking).
 * Si no esta configurada se genera una aleatoria (equivalente a `openssl rand -hex 24`) que dura
 * lo que dure el proceso; en Azure se fija como Application setting para que sea estable.
 */
let generada: string | null = null;

/** Valor real de la variable (ignora vacio, PENDIENTE... y el placeholder <...> de .env.example). */
const claveEnv = () => {
  const v = claveConfigurada(process.env.RENTAFACIL_API_KEY);
  return v && !v.startsWith('<') ? v : null;
};

export function rentafacilApiKey(): string {
  const env = claveEnv();
  if (env) return env;
  if (!generada) generada = randomBytes(24).toString('hex');
  return generada;
}

export const rentafacilApiKeyGenerada = () => !claveEnv();

/** S02: para logs, nunca la clave completa (primeros 4 + ultimos 4 caracteres). */
export function enmascararSecreto(v: string | null | undefined): string {
  const s = String(v ?? '');
  if (!s) return 'NOT_SET';
  return s.length <= 12 ? '***' : `${s.slice(0, 4)}***${s.slice(-4)}`;
}

/** X-API-Key aceptadas en /api/v3: RENTAFACIL_API_KEY (Booking) y API_KEY_INTERNAL (propia, opcional). */
export function clavesApiV3(): string[] {
  return [rentafacilApiKey(), claveConfigurada(process.env.API_KEY_INTERNAL)].filter((k): k is string => !!k);
}

export function claveValidaV3(apiKey: string): boolean {
  const a = Buffer.from(String(apiKey ?? '').trim());
  if (!a.length) return false;
  return clavesApiV3().some((e) => { const b = Buffer.from(e); return a.length === b.length && timingSafeEqual(a, b); });
}

/** Rutas M2M del Booking que exigen credencial: /api/v3/autos/orders*, /api/v3/autos/reservas*, /api/v3/clientes*. */
export const RUTA_PROTEGIDA_V3 = /^\/api\/v3\/(autos\/(orders|reservas)|clientes)(\/|$)/i;

export const DETALLE_MISSING_API_KEY =
  'Falta el header X-API-Key o es invalido. Si eres un socio integrador, usa la X-API-Key que te proporcionamos. ' +
  'Si eres un usuario del panel, autentica primero con POST /api/v1/auth/token.';

export function problemaApiKey(req: Request) {
  return {
    type: 'https://rentafacil.ec/errors/unauthorized',
    title: 'Unauthorized',
    status: 401,
    detail: DETALLE_MISSING_API_KEY,
    code: 'MISSING_API_KEY',
    instance: req.originalUrl ?? req.url,
    correlation_id: correlationIdDe(req) || null,
    timestamp: new Date().toISOString(),
  };
}

/** Variantes de cabecera que algunos clientes usan para la API key (Node las entrega en minusculas). */
const CABECERAS_API_KEY = ['x-api-key', 'api-key', 'apikey', 'x-apikey'];

const primera = (v: string | string[] | undefined) => String(Array.isArray(v) ? v[0] ?? '' : v ?? '').trim();

/**
 * Credencial de /api/v3 con prioridad X-API-Key (fix del Booking):
 *  1) X-API-Key (case-insensitive, con trim; tambien api-key / apikey / x-apikey)
 *  2) Authorization: ApiKey <clave>, o Authorization: Bearer <clave> cuando <clave> es la API key
 *     (no un JWT): algunos clientes M2M la envian asi
 *  3) Authorization: Bearer <JWT> -> panel web (lo valida V3AuthGuard)
 */
export function credencialV3(req: Pick<Request, 'headers'>): { apiKey: string; jwt: boolean } {
  for (const h of CABECERAS_API_KEY) {
    const v = primera(req.headers[h]);
    if (v) return { apiKey: v, jwt: false };
  }
  const auth = primera(req.headers['authorization']);
  const m = /^(Bearer|ApiKey|Api-Key)\s+(.+)$/i.exec(auth);
  if (!m) return { apiKey: '', jwt: false };
  const valor = m[2].trim();
  if (m[1].toLowerCase() !== 'bearer') return { apiKey: valor, jwt: false };
  if (claveValidaV3(valor)) return { apiKey: valor, jwt: false };
  return { apiKey: '', jwt: true };
}

/** [AUTH-DEBUG]: nombres de las cabeceras recibidas (nunca valores de credenciales). */
export function cabecerasRecibidas(req: Pick<Request, 'headers'>): string {
  return Object.keys(req.headers ?? {}).sort().join(', ');
}

const prefijo = (k: string) => `${k.slice(0, 8)}...`;

/**
 * Middleware de /api/v3 (Ajuste 4 del feedback del Booking): en las rutas protegidas exige una
 * X-API-Key valida. Orden: 1ro X-API-Key (si viene, se valida y decide); 2do JWT del panel web
 * (Authorization: Bearer, lo valida V3AuthGuard). Sin credenciales o con una X-API-Key que no
 * coincide -> 401 MISSING_API_KEY. Solo actua sobre /api/v3: /api/v1 y /api/v2 no se tocan.
 */
export function apiKeyV3Middleware(req: Request, res: Response, next: NextFunction): void {
  const ruta = (req.originalUrl ?? req.url ?? '').split('?')[0];
  if (req.method === 'OPTIONS' || !RUTA_PROTEGIDA_V3.test(ruta)) return next();

  const { apiKey, jwt } = credencialV3(req);
  if (apiKey) {
    if (claveValidaV3(apiKey)) {
      log.info('AUTH', `${ruta} -> X-API-Key valida -> OK sender=BOOKING`);
      return next();
    }
    log.warn('AUTH', `${ruta} -> 401 MISSING_API_KEY X-API-Key invalida: ${prefijo(apiKey)}`);
  } else if (jwt) {
    log.info('AUTH', `${ruta} -> OK sender=WEB_JWT`);
    return next();
  } else {
    log.warn('AUTH', `${ruta} -> 401 MISSING_API_KEY sin X-API-Key`);
    log.warn('AUTH-DEBUG', `Headers recibidos: ${cabecerasRecibidas(req)}`);
  }
  res.status(401).type('application/problem+json').json(problemaApiKey(req));
}
