# Auditoría de Seguridad — RentaFacil EC

## Resumen Ejecutivo
- **Fecha:** 2026-11-28 (pruebas DAST: 2026-11-29 01:52–02:05 UTC)
- **Autor:** Anthony Rosero (ejecutada con Claude Code)
- **Alcance:** SAST + DAST + IAST + revisión de configuración, sobre el backend NestJS (`backend/`), el frontend React/Vite (`frontend/`), la API en producción (`https://rentafacil-autos-api.azurewebsites.net`), el frontend en Vercel, Supabase y CloudAMQP. El Booking Central quedó fuera del alcance.
- **Commit auditado:** `8767945` (rama `main`, árbol de trabajo limpio)
- **Hallazgos totales: 24**
  - Critical: **1**
  - High: **4**
  - Medium: **6**
  - Low: **10**
  - Info: **3**

**Veredicto: todavía NO está listo para el Reto 3.** Hay 1 hallazgo crítico que debes atender **de inmediato**: las credenciales de administrador publicadas en el repositorio público funcionan en producción. Además hay 4 hallazgos High.

La base del código es sólida. No se encontraron SQLi, NoSQLi, XSS, XXE, path traversal, IDOR en órdenes ni mass assignment. Las contraseñas usan scrypt con `timingSafeEqual`, el `JWT_SECRET` de producción está bien configurado, Supabase no expone los esquemas `db_*` a la REST pública y CloudAMQP usa `amqps://`. Casi todos los problemas son de **configuración y autorización**, no de calidad del código.

### Limitaciones de esta auditoría
| Prueba | Estado | Motivo |
|---|---|---|
| 2.8 Nuclei | No ejecutada | No estaba instalado |
| 2.9 OWASP ZAP baseline | No ejecutada | El daemon de Docker Desktop no estaba corriendo |
| 3.1 e2e | 59/59 saltadas | No hay `TEST_DATABASE_URL`, y `test/setup-env.ts` impide a propósito usar la BD de producción. Como sustituto se corrieron las 216 pruebas unitarias (todas pasan), que incluyen supertest sobre la app real |
| 4.1/4.4 Azure y Vercel por CLI | Parcial | La sesión de `az` expiró (AADSTS50173) y no hay CLI de Vercel. Se infirió el estado por DAST |
| 4.3 Colas anónimas en CloudAMQP | No verificada | Requiere la consola o la API de gestión de CloudAMQP |

Ninguna herramienta modificó código, `package.json`, lockfiles ni infraestructura. ESLint y Semgrep se instalaron en una carpeta temporal.

---

## Remediación aplicada (2026-11-28)

Fixes aplicados en el commit `security: fix compliant with OpenAPI v3 contract`, sin modificar el contrato `backend/contracts/autos-openapi-v3.yaml`, la base de datos ni la lógica de negocio. Pruebas unitarias: 227 pasan, 3 saltadas (230). Smoke tests en producción después del despliegue: OK (incluye reserva + cancelación con `auto.order.confirmed` y `auto.order.cancelled` entregados a RabbitMQ en el primer intento, `correlation_id` propagado y circuit breaker `CLOSED`).

**Resueltos:** 4 High (D02, D03, D04, S01 parcial), 5 Medium (D05, D06, D07, D08, S02), 1 Low (I01).

### Antes vs Después
| ID | Antes | Después |
|----|-------|---------|
| D02 | Intentos ilimitados de login | 11vo intento en 60 s: 429 Problem Details + `Retry-After: 60` |
| D03 | `http://` respondía 200 (`httpsOnly=false`, FTPS habilitado) | `http://` responde 301 a `https://`; TLS 1.2 mínimo; FTP/FTPS deshabilitado |
| D04 | JWT de CLIENTE: 200 con PII de otros clientes | JWT de CLIENTE: 403; X-API-Key (Booking), ADMIN y MANTENIMIENTO: 200 |
| S01 | Backend producción: 17 vulnerabilidades (9 high); frontend: 6 | Backend producción: 11 (2 high); frontend: 4 |
| D05 | Técnico cancelaba cualquier reserva (registrado como ADMIN) | Técnico: 403 en v2 y v3; el cliente queda registrado como `CLIENTE` |
| D06 | Sin HSTS/nosniff/X-Frame-Options; `X-Powered-By: Express` | HSTS, nosniff, `X-Frame-Options`, `Referrer-Policy`, COOP/CORP; sin `X-Powered-By` |
| D07 | `vercel.json` solo con `rewrites` | `rewrites` + headers de seguridad en `/(.*)` |
| D08 | `client_id` real (UUID) en el feed público | `client_id` como hash SHA-256 de 12 hex |
| S02 | API key completa en el log de arranque | Solo 4 primeros y 4 últimos caracteres |
| I01 | Byte nulo: 500 con el mensaje de PostgreSQL | Byte nulo: 400 `VALIDATION_FAILED`; 500 genérico con `correlation_id` |

---

## Hallazgos por categoría

| ID | Severidad | Metodología | Categoría | Descripción corta | Archivo/Endpoint | Estado |
|----|-----------|-------------|-----------|-------------------|------------------|--------|
| D01 | **Critical** | SAST+DAST | Auth | Credenciales por defecto (incluido admin) publicadas en un repo público y válidas en producción | `README.md:342-344`, `docs/FICHA_ACCESO_PROFESOR.md:11,14`, `seed.ts:240-244` | Abierto |
| D02 | High | DAST+SAST | Auth | `/auth/token` sin rate limiting ni bloqueo de cuenta | `POST /api/v1/auth/token` · `auth-demo.controller.ts:54` | RESUELTO (2026-11-28) |
| D03 | High | DAST | Transporte | HTTPS Only desactivado: la API (incluido el login) responde por HTTP plano | `http://rentafacil-autos-api.azurewebsites.net/*` | RESUELTO (2026-11-28) |
| D04 | High | DAST+SAST | AuthZ | Cualquier JWT de rol CLIENTE (con autoregistro abierto) puede leer nombre, email y cédula de otros clientes | `GET/POST /api/v3/clientes` · `clientes.controller.ts:27-63` | RESUELTO (2026-11-28) |
| S01 | High | SAST | Dependencias | 17 vulnerabilidades en dependencias de producción (9 high): Nest 10, body-parser, lodash, js-yaml, multer | `backend/package.json` | RESUELTO parcial (2026-11-28) |
| D05 | Medium | DAST+SAST | AuthZ | El técnico (MANTENIMIENTO) puede cancelar cualquier reserva y queda registrado como ADMIN | `POST /api/v{2,3}/autos/orders/:id/cancel` · `v2-auth.guard.ts:97` | RESUELTO (2026-11-28) |
| D06 | Medium | DAST | Headers | La API no envía HSTS, nosniff, X-Frame-Options, CSP, Referrer-Policy ni Permissions-Policy; sí expone `X-Powered-By: Express` | `/api/*` · `main.ts` | RESUELTO (2026-11-28) |
| D07 | Medium | DAST | Headers | El frontend en Vercel no tiene CSP, X-Frame-Options ni nosniff, así que el panel admin se puede incrustar (clickjacking) | `frontend/vercel.json` | RESUELTO (2026-11-28) |
| D08 | Medium | DAST+SAST | Exposición | `/api/v3/autos/eventos` es público y expone PNR, order_id, client_id y correlation_id | `autos-v3.controllers.ts:44-47` | RESUELTO (2026-11-28) |
| S02 | Medium | SAST | Logging | `RENTAFACIL_API_KEY` se imprime completa en el log de cada arranque | `main.ts:277` | RESUELTO (2026-11-28) |
| S03 | Medium | SAST | Crypto | La conexión TLS a Supabase no verifica el certificado (`rejectUnauthorized: false`) | `database.ts:24,49` | Abierto |
| S04 | Low | SAST+DAST | CORS | Regex `*.vercel.app` y `*.azurewebsites.net` con `credentials: true` (hoy lo mitiga el CORS de Azure) | `app.setup.ts:22-23` | Abierto |
| S05 | Low | SAST+DAST | Crypto | Fallback hardcodeado de `JWT_SECRET` (`dev-secret-change-me`); en producción no está activo | `common.module.ts:14` | Abierto |
| S06 | Low | SAST+DAST | Validación | Los endpoints v3 usan `@Body() body: any` sin DTO y aceptan objetos o arrays donde esperan strings | `autos-v3.controllers.ts`, `clientes.controller.ts` | Abierto |
| I01 | Low | IAST | Errores | Un byte nulo en el email de `/auth/token` produce un 500 que filtra el mensaje de PostgreSQL | `http-exception.filter.ts:73-74` | RESUELTO (2026-11-28) |
| S07 | Low | SAST | Rate limit | La clave de `RateLimitGuard` usa `X-Affiliate-Id` (controlado por el cliente) y no hay `trust proxy` | `rate-limit.guard.ts:174` | Abierto |
| S08 | Low | Config | BD | La app conecta como `postgres` (BYPASSRLS) y RLS está desactivado en las 17 tablas | Supabase `db_*` | Abierto |
| S09 | Low | SAST | Config | TypeORM `synchronize` está activo por defecto en producción | `database.ts:47` | Abierto |
| S10 | Low | SAST | Sesión | JWT de 24 h guardado en `localStorage`, sin refresh ni revocación | `AuthContext.tsx:33` | Abierto |
| S11 | Low | SAST | Dependencias | Vulnerabilidades en dependencias de desarrollo y build: frontend 3 high (vite, follow-redirects, source-map-js), backend 13 adicionales | `frontend/package.json`, devDeps | Abierto |
| I02 | Low | IAST+SAST | Logging | `X-Correlation-Id` solo se limita a 120 caracteres, sin lista blanca, así que permite falsificar líneas de log | `correlation.ts:13-14` | Abierto |
| D09 | Info | DAST | Exposición | Swagger público documenta 20 rutas `/admin` (protegidas con 401/403) | `/api/docs-json` | Abierto |
| D10 | Info | DAST | Exposición | `/health` expone el host gRPC interno, la versión y el uptime | `/api/v3/autos/health` | Abierto |
| S12 | Info | SAST | Secretos | Gitleaks dio 2 hallazgos en el historial; ambos son claves de prueba (falsos positivos) | `test/setup-env.ts:17`, `booking-auth-fix.spec.ts:60` | Cerrado (FP) |

---

## Detalle por hallazgo

### D01 - [Critical] Credenciales por defecto publicadas y válidas en producción (incluido ADMIN)
**Metodología:** SAST + DAST
**Categoría OWASP:** A07:2021 - Identification and Authentication Failures
**Ubicación:** `README.md:342-344`, `docs/FICHA_ACCESO_PROFESOR.md:11,14`, `backend/src/modules/autos/seeds/seed.ts:240-244`. El repositorio `github.com/ajrm18/booking-rentafacil-reto1` es **PÚBLICO**.

**Descripción:**
El seed crea 4 usuarios con contraseñas fijas (`admin`, `maria`, `carlos`, `tecnico`), y esas mismas contraseñas están documentadas en texto plano en el README y en la ficha del profesor. Producción corre con `SEED_ON_START` y las contraseñas nunca se rotaron.

**Evidencia:**
```
admin   (admin@rentafacil.ec   / password del README) : HTTP 201 role=admin
maria   (maria@example.com     / password del README) : HTTP 201 role=client
carlos  (carlos@example.com    / password del README) : HTTP 201 role=client
tecnico (tecnico@rentafacil.ec / password del README) : HTTP 201 role=mechanic
```

**Impacto:**
Cualquier persona en Internet obtiene un JWT de administrador. Con él puede:
- hacer CRUD de usuarios, vehículos, órdenes y webhooks;
- leer la PII de todos los clientes;
- registrar webhooks hacia URLs arbitrarias;
- cancelar reservas.

Combinado con D02 (sin rate limit) y D03 (HTTP plano), no hace falta ninguna técnica.

**Recomendación:**
1. Rotar YA las 4 contraseñas con valores aleatorios largos. Hay que cambiarlas, no basta con borrarlas del README, porque siguen en el historial git.
2. Quitar las contraseñas del README y del seed; que el seed las lea de variables de entorno (`SEED_ADMIN_PASSWORD`…) o genere una aleatoria e imprima solo un aviso.
3. Entregar la ficha del profesor por un canal privado.

**Esfuerzo estimado:** S

### D02 - [High] `/auth/token` sin rate limiting ni bloqueo de cuenta
**Estado:** RESUELTO (2026-11-28), commit `security: fix compliant with OpenAPI v3 contract`. `LoginThrottlerGuard` (`@nestjs/throttler`) en `POST /api/v1/auth/token`: 10 intentos/min por IP real (`trust proxy` 1, sin puerto). El 11vo responde 429 Problem Details (`RATE_LIMIT_EXCEEDED`, `correlation_id`, `instance`, `timestamp`) con `Retry-After: 60`. No se aplica a rutas con X-API-Key.
**Metodología:** DAST + SAST
**Categoría OWASP:** A07:2021
**Ubicación:** `backend/src/modules/autos/auth-demo.controller.ts:54-76`. `/auth/register` sí tiene `@UseGuards(RateLimitGuard)`; `/auth/token` no.

**Evidencia:**
```
intento 1..10: HTTP 401 (1.2-1.8 s cada uno), sin 429, sin Retry-After, sin bloqueo
```

**Impacto:**
Permite fuerza bruta y credential stuffing sin límite. Las contraseñas del dominio son débiles (`Xxxx12345`).

**Recomendación:**
- Agregar un throttling específico para login (p. ej. 5 intentos/min por IP + email) con `@nestjs/throttler`.
- Activar `app.set('trust proxy', 1)` para que `req.ip` sea la IP real detrás de ARR.
- Opcional: bloqueo temporal tras N fallos.

**Esfuerzo estimado:** S

### D03 - [High] HTTPS Only desactivado en Azure App Service
**Estado:** RESUELTO (2026-11-28), commit `security: fix compliant with OpenAPI v3 contract`. `httpsOnly=true`, `minTlsVersion=1.2`, `ftpsState=Disabled`. `http://` responde 301 a `https://`.
**Metodología:** DAST
**Categoría OWASP:** A02:2021 - Cryptographic Failures
**Ubicación:** configuración de la Web App `rentafacil-autos-api`

**Evidencia:**
```
GET  http://rentafacil-autos-api.azurewebsites.net/api/v3/autos/health -> 200 (sin 301)
POST http://rentafacil-autos-api.azurewebsites.net/api/v1/auth/token   -> 401 (procesa credenciales en claro)
```
TLS 1.2 y 1.3 están bien y el certificado `*.azurewebsites.net` es válido hasta 2027-06-02. Tampoco hay HSTS (D06).

**Impacto:**
Un cliente mal configurado (o un socio que use `http://`) envía contraseñas, JWT y `X-API-Key` en texto plano.

**Recomendación:**
Activar HTTPS Only (301 a HTTPS), fijar TLS mínimo 1.2 y agregar HSTS.

**Esfuerzo estimado:** S

### D04 - [High] Exposición de PII de clientes a cualquier usuario con rol CLIENTE
**Estado:** RESUELTO (2026-11-28), commit `security: fix compliant with OpenAPI v3 contract`. `@Roles('ADMIN','MANTENIMIENTO','B2B')` en `GET` y `POST /api/v3/clientes`. Un JWT de CLIENTE recibe 403; el Booking (X-API-Key) y el panel admin siguen en 200.
**Metodología:** DAST + SAST
**Categoría OWASP:** A01:2021 - Broken Access Control
**Ubicación:** `backend/src/modules/clientes/clientes.controller.ts:27-63`. `ClientesController` tiene `@UseGuards(V3AuthGuard)` pero ningún `@Roles`.

**Descripción:**
`apiKeyV3Middleware` deja pasar cualquier `Bearer` que no sea la API key, y `V3AuthGuard` acepta cualquier JWT válido. Como `POST /api/v1/auth/register` es público, **cualquiera** puede crearse un rol CLIENTE y:
- buscar por email o cédula: `GET /clientes?identificacion=...` sirve para enumerar cédulas;
- o hacer `POST /clientes` con un email o cédula existente, que devuelve el registro ajeno.

**Evidencia:**
```
maria (CLIENTE) GET /api/v3/clientes?email=<otro cliente>
-> 200 {"client_id":"79cf0e5f-...","nombre":"QA***","email":"***@example.com","identificacion":"171*******"}
```

**Impacto:**
Fuga de datos personales (nombre, email, cédula), relevante para la LOPDP de Ecuador.

**Recomendación:**
Restringir los dos endpoints a `@Roles('B2B', 'ADMIN', 'MANTENIMIENTO')`. El frontend solo usa `POST /clientes` desde `ClientesAdmin` (rol admin), así que no se rompe nada.

**Esfuerzo estimado:** S

### S01 - [High] Dependencias de producción vulnerables (framework Nest 10)
**Estado:** RESUELTO parcial (2026-11-28), commit `security: fix compliant with OpenAPI v3 contract`. `npm audit fix` (sin `--force`) y `overrides` de parches de la misma versión mayor (body-parser, lodash, qs, multer, js-yaml). Backend producción: 17 (9 high) a 11 (2 high, de `@nestjs/core` y `@nestjs/microservices`). Frontend: 6 a 4.
**Metodología:** SAST (npm audit)
**Categoría OWASP:** A06:2021 - Vulnerable and Outdated Components
**Ubicación:** `backend/package.json`. Con `npm audit --omit=dev` hay 17 vulnerabilidades (9 high, 8 moderate); el total con devDeps es 30 (14 high).

**Evidencia** (extracto de `docs/seguridad/sast-raw.txt`):
```
HIGH @nestjs/core <=11.1.17          GHSA-36xv-jgw5-4q75 Improper neutralization ... ('Injection')
HIGH @nestjs/microservices <=11.2.4  GHSA-hpwf-8g29-85qm / GHSA-m8vh-jmq9-5rjg / GHSA-96h4-vgxj-gvm2 (DoS TCP transport)
HIGH body-parser <=1.20.8            GHSA-v422-hmwv-36x6 / GHSA-27r3-jxmh-p828 (DoS)
HIGH multer <=2.4.0                  9 advisories DoS (multer no se usa: no hay FileInterceptor)
HIGH lodash 4.0.0-4.17.23 · HIGH js-yaml 4.0.0-4.3.1 · HIGH @nestjs/swagger · @nestjs/config · @nestjs/platform-express
```

**Impacto:**
La explotabilidad real es moderada. body-parser afecta a todos los endpoints JSON (DoS); multer y el transporte TCP de microservices no se usan (solo gRPC). Aun así, el framework base va una versión mayor atrás.

**Recomendación:**
1. Aplicar ya `npm audit fix` (no rompe nada).
2. Planificar la migración a Nest 11 (11.2.12) al inicio del Reto 3.

**Esfuerzo estimado:** M

### D05 - [Medium] El técnico puede cancelar reservas de cualquier cliente
**Estado:** RESUELTO (2026-11-28), commit `security: fix compliant with OpenAPI v3 contract`. `@Roles('CLIENTE','ADMIN','B2B')` en `POST /api/v{2,3}/autos/orders/:id/cancel`: el técnico recibe 403. El `solicitante` registrado es `CLIENTE` cuando cancela un cliente.
**Metodología:** DAST + SAST
**Categoría OWASP:** A01:2021
**Ubicación:**
- `autos-v2/v2-auth.guard.ts:97`: `veTodo` incluye `MANTENIMIENTO`.
- `autos-v3/autos-v3.controllers.ts:130` y `autos-v2/autos-v2.controllers.ts` (cancel): no tienen `@Roles`.
- `reservas-v2.service.ts:243`: el solicitante se registra como `'ADMIN'`.

**Evidencia** (sobre una orden ya CANCELLED, sin cambio de estado):
```
tecnico POST /api/v3/autos/orders/RFN9T7NM/cancel -> 200 {"status":"CANCELLED",...}
tecnico POST /api/v2/autos/orders/RFN9T7NM/cancel -> 409 ORDER_ALREADY_CANCELLED (pasó la autorización)
```

**Impacto:**
Un técnico (o quien tenga sus credenciales, ver D01) puede cancelar y reembolsar reservas ajenas, y la auditoría queda como ADMIN.

**Recomendación:**
Agregar `@Roles('CLIENTE', 'ADMIN', 'B2B')` a los endpoints de cancelación v2 y v3.

**Esfuerzo estimado:** S

### D06 - [Medium] Faltan headers de seguridad HTTP en la API
**Estado:** RESUELTO (2026-11-28), commit `security: fix compliant with OpenAPI v3 contract`. `helmet` (sin CSP/COEP para no romper Swagger UI, CORP `cross-origin`): HSTS, `nosniff`, `X-Frame-Options: SAMEORIGIN`, `Referrer-Policy`, sin `X-Powered-By`, también en los 401 del middleware de X-API-Key.
**Metodología:** DAST
**Categoría OWASP:** A05:2021 - Security Misconfiguration
**Ubicación:** `backend/src/main.ts` (no usa `helmet`)

**Evidencia:**
- Ausentes: HSTS, X-Content-Type-Options, X-Frame-Options, CSP, Referrer-Policy, Permissions-Policy.
- Presente: `X-Powered-By: Express`.

**Impacto:**
- Sin HSTS, el downgrade a HTTP (D03) es posible.
- Sin nosniff, hay riesgo de MIME sniffing de los JSON que reflejan input (S06).
- Expone el stack (fingerprinting).

**Recomendación:**
Usar `helmet` (con CSP relajada solo en las rutas `/api/*docs`) y `app.disable('x-powered-by')`.

**Esfuerzo estimado:** S

### D07 - [Medium] Frontend sin CSP ni protección contra clickjacking
**Estado:** RESUELTO (2026-11-28), commit `security: fix compliant with OpenAPI v3 contract`. `frontend/vercel.json` con `headers` (nosniff, `X-Frame-Options: SAMEORIGIN`, `Referrer-Policy`, HSTS, `Permissions-Policy`), conservando los `rewrites`.
**Metodología:** DAST
**Categoría OWASP:** A05:2021
**Ubicación:** `frontend/vercel.json`, que solo tiene `rewrites`.

**Evidencia:**
Vercel envía HSTS, pero no CSP, X-Frame-Options, nosniff, Referrer-Policy ni Permissions-Policy.

**Impacto:**
- El panel `/admin` se puede incrustar en un iframe (clickjacking).
- Sin CSP, un XSS futuro robaría el JWT de `localStorage` (S10).

**Recomendación:**
Agregar un bloque `headers` en `vercel.json` (comando abajo).

**Esfuerzo estimado:** S

### D08 - [Medium] `/api/v3/autos/eventos` público con datos operativos internos
**Estado:** RESUELTO (2026-11-28), commit `security: fix compliant with OpenAPI v3 contract`. En la respuesta de `/api/v3/autos/eventos`, `client_id` y `data.client_id` se reemplazan por SHA-256 truncado a 12 hex. Los CloudEvents publicados en RabbitMQ no cambian.
**Metodología:** DAST + SAST
**Categoría OWASP:** A01:2021
**Ubicación:** `autos-v3/autos-v3.controllers.ts:44-47`. Tiene `@ToleranteSinCredenciales()`, que da el rol B2B a peticiones anónimas, y ese rol satisface `@Roles('ADMIN','MANTENIMIENTO','B2B')`.

**Evidencia:**
```
GET /api/v3/autos/eventos (sin credenciales) -> 200, 10 CloudEvents
data: pnr, order_id, client_id, estado, destino, http_status, resultado + correlation_id
```

**Impacto:**
Enumeración de PNR, order_id y client_id. El acceso a las órdenes sigue protegido por owner (sin IDOR), pero el endpoint revela actividad del negocio y alimenta otros ataques.

**Recomendación:**
Quitar `@ToleranteSinCredenciales()` de este endpoint, o devolver solo eventos de stock sin identificadores.

**Esfuerzo estimado:** S

### S02 - [Medium] API key de integración impresa en claro en cada arranque
**Estado:** RESUELTO (2026-11-28), commit `security: fix compliant with OpenAPI v3 contract`. El log de arranque muestra solo `RENTAFACIL_API_KEY configured: xxxx***xxxx` (4 primeros y 4 últimos caracteres).
**Metodología:** SAST (confirmado por revisión de código)
**Categoría OWASP:** A09:2021 - Security Logging and Monitoring Failures
**Ubicación:** `backend/src/main.ts:277`

**Evidencia:**
```ts
log.info('STARTUP', `RENTAFACIL_API_KEY=${rentafacilApiKey()}`);
```

**Impacto:**
Cualquiera con acceso al Log Stream o a los logs de Azure (o a un agregador futuro en el Reto 3) obtiene la credencial M2M del Booking, que da acceso total como rol B2B a órdenes y clientes.

**Recomendación:**
- Loguear solo un prefijo o un fingerprint (`k.slice(0,4)+'…'`, o un SHA-256 truncado).
- Rotar la clave después del fix.

**Esfuerzo estimado:** S

### S03 - [Medium] TLS a Supabase sin verificación de certificado
**Metodología:** SAST (Semgrep `bypass-tls-verification`)
**Categoría OWASP:** A02:2021
**Ubicación:** `backend/src/common/database.ts:24,49` y `scripts/migrate-to-supabase.ts:86,92`

**Evidencia:**
```
ssl: ssl ? { rejectUnauthorized: false } : false
```

**Impacto:**
Hay cifrado, pero sin autenticar al servidor, así que un MITM en la red entre Azure y Supabase podría capturar la contraseña de la BD y los datos.

**Recomendación:**
Usar `{ rejectUnauthorized: true, ca: <Supabase root CA> }`. El certificado se descarga en Supabase → Settings → Database → SSL.

**Esfuerzo estimado:** S

### S04 - [Low] CORS con regex comodín y `credentials: true`
**Ubicación:** `app.setup.ts:22-23` (`/\.vercel\.app$/`, `/\.azurewebsites\.net$/`)

**Evidencia:**
En producción, `https://attacker-rf.vercel.app` recibe `400 The origin ... is not allowed`. Eso lo hace el CORS de plataforma de Azure, que reemplaza al de la app.

**Riesgo:**
Al migrar a contenedores o microservicios (Reto 3) desaparece la capa de Azure, y cualquiera con un deploy gratis en Vercel sería un origen permitido.

**Recomendación:**
Reemplazar los regex por la lista exacta de previews propios. **Esfuerzo:** S

### S05 - [Low] Fallback hardcodeado de `JWT_SECRET`
**Ubicación:** `common/common.module.ts:14` (`|| 'dev-secret-change-me'`)

**Evidencia:**
Un JWT admin forjado con ese secreto es rechazado (401) en `/api/v1/admin/stats` y `/api/v3/autos/orders`. Hoy no es explotable.

**Riesgo:**
Si la variable se pierde en un redeploy, cualquiera podría forjar tokens de admin.

**Recomendación:**
Fallar al arrancar si falta `JWT_SECRET` cuando `NODE_ENV=production`. **Esfuerzo:** S

### S06 - [Low] Endpoints v3 sin DTO tipado (`body: any`)
**Ubicación:** `autos-v3.controllers.ts:109-179` (search, orders/create, cancel, checkin) y `clientes.controller.ts:52,86`

**Evidencia:**
`/autos/search` responde 200 con `pickup_location` como objeto `{"$ne":null}`, array, número o `<script>` (reflejado en el JSON), con `driver_age: "30; DROP TABLE vehicles"` y con un body `[1,2,3]`. El fuzzing dio 15 de 36 variaciones con 200 en search.

**Recomendación:**
Crear DTOs con class-validator para v3; el `ValidationPipe` global con `whitelist` + `forbidNonWhitelisted` ya está configurado. **Esfuerzo:** M

### I01 - [Low] 500 con detalle interno de PostgreSQL ante un byte nulo
**Estado:** RESUELTO (2026-11-28), commit `security: fix compliant with OpenAPI v3 contract`. `@Matches` sin byte nulo en email/password de `/auth/token` y `/auth/register` (400 `VALIDATION_FAILED`). Los errores no controlados responden `detail: "An internal error occurred"` (v2/v3 conservan `correlation_id`); el mensaje real solo va al log.
**Ubicación:** `POST /api/v1/auth/token` · `http-exception.filter.ts:73-74`, que copia `exception.message` de errores no-HTTP al `detail`.

**Evidencia:**
```
{"email":"a\u0000b@x.ec","password":"x"} -> 500 {"title":"Error interno del servidor","detail":"invalid byte sequence for encoding \"UTF8\": 0x00"}
```

**Recomendación:**
- En errores no-HTTP, responder un `detail` genérico y loguear el mensaje real.
- Rechazar `\u0000` en los DTOs.

**Esfuerzo:** S

### S07 - [Low] `RateLimitGuard` evadible
**Ubicación:** `rate-limit.guard.ts:174`

**Descripción:**
La clave es `${x-affiliate-id}|${req.ip}`:
- Rotar el header `X-Affiliate-Id` crea un bucket nuevo.
- Sin `trust proxy`, `req.ip` es la IP del front-end de Azure, que todos los clientes comparten.
- Además el contador vive en memoria y no se comparte entre instancias.

**Recomendación:**
`trust proxy` + clave solo por IP (y por email en login); en el Reto 3 mover el contador a Redis. **Esfuerzo:** S

### S08 - [Low] Rol de BD privilegiado y RLS desactivado
**Evidencia** (consulta de catálogo de solo lectura):
- 17 tablas en 9 esquemas `db_*`, ninguna con RLS.
- `current_user = postgres` (`rolbypassrls = true`).
- `anon` no tiene USAGE en ningún esquema `db_*` ni grants de tablas, así que la REST pública de Supabase **no** las expone (OK).

**Riesgo:**
Es defensa en profundidad: si un día hay SQLi o se expone un esquema, no queda una segunda barrera.

**Recomendación:**
Usar un rol de aplicación por microservicio con permisos solo sobre su esquema (encaja con Database-per-Service en el Reto 3). **Esfuerzo:** M

### S09 - [Low] TypeORM `synchronize` activo en producción
**Ubicación:** `database.ts:47`, que lo activa salvo que `DB_SYNCHRONIZE=false`.

**Riesgo:**
Un cambio de entidad puede alterar o borrar columnas en producción.

**Recomendación:**
`DB_SYNCHRONIZE=false` en Azure y migraciones versionadas. **Esfuerzo:** S

### S10 - [Low] JWT en `localStorage` con 24 h de vida y sin revocación
**Ubicación:** `frontend/src/context/AuthContext.tsx:33`; `expires_in: 86400` en `auth-demo.controller.ts:101`.

**Recomendación:**
- Tokens cortos (15–60 min) con refresh token.
- O una cookie `HttpOnly; Secure; SameSite=Strict`.
- Junto con CSP (D07).

**Esfuerzo:** M

### S11 - [Low] Dependencias vulnerables de desarrollo y build
**Evidencia:**
- Frontend: 6 vulnerabilidades (vite ≤6.4.3, esbuild ≤0.24.2, follow-redirects 1.16.0-1.16.1, source-map-js, react-router 6.x open-redirect moderado).
- Backend devDeps: 13 adicionales (`@nestjs/cli`, glob, ajv, tmp…).

**Riesgo:**
Afectan al servidor de desarrollo y al build, no al runtime servido. La excepción es react-router (moderado).

**Recomendación:**
`npm audit fix` y migrar a vite ≥6.4.4 / react-router-dom 7 cuando se pueda. **Esfuerzo:** M

### I02 - [Low] `X-Correlation-Id` sin sanitizar
**Ubicación:** `common/correlation.ts:13-14`. Solo valida longitud ≤120; se refleja en la respuesta y entra en los logs de texto y en los CloudEvents.

**Recomendación:**
Aceptarlo solo si coincide con `/^[A-Za-z0-9._:-]{1,120}$/` y, si no, generar un UUID. **Esfuerzo:** S

### D09 - [Info] Swagger público documenta rutas de administración
`/api/docs-json` lista 20 rutas `/admin` (todas responden 401/403 sin un token adecuado). Conviene proteger `/api/*docs` con basic-auth en producción o desactivarlo.

### D10 - [Info] `/health` revela topología interna
Expone `grpc_push_booking: "CLOSED rda1-backend-integracion-sistemas.onrender.com:50051"`, la versión y el uptime. No expone variables de entorno ni secretos (verificación 4.1 OK).

### S12 - [Info] Gitleaks: sin secretos reales en el historial git
Gitleaks escaneó los 19 commits con `--redact` y dio 2 coincidencias, ambas claves de prueba:
- `test-rentafacil-api-key-...` en `test/setup-env.ts:17`
- `clave-mala-...` en `booking-auth-fix.spec.ts:60`

Los archivos `backend/.env` y `frontend/.env` (que sí tienen secretos reales) están en `.gitignore` y **nunca se commitearon**. Ojo: `backend/.env` local apunta a la BD de producción.

---

## Controles verificados (sin hallazgo)
| Control | Resultado |
|---|---|
| SQLi / NoSQLi / XXE / path traversal (12 payloads DAST + grep) | No vulnerable. TypeORM con parámetros en todos los `where`; el único SQL interpolado es `CREATE SCHEMA` con una constante |
| `eval`, `innerHTML`, `dangerouslySetInnerHTML` | 0 usos |
| IDOR en órdenes (v1/v2/v3, por UUID y PNR, GET y cancel) | 404 para el no dueño |
| Mass assignment en `POST /clientes` | Campos extra ignorados; no se persistió `role`, `isAdmin`, `client_id` ni `origen` |
| Hash de contraseñas | scrypt con salt de 16 bytes + `timingSafeEqual` |
| Comparación de API keys | `timingSafeEqual` |
| `JWT_SECRET` de producción | Configurado; un JWT forjado con el secreto por defecto es rechazado |
| Idempotency-Key | Regex UUID v4 estricto (`idempotency-v2.guard.ts:6`) |
| CORS en producción | El CORS de Azure rechaza orígenes no listados |
| TLS de la API | TLS 1.2/1.3 con ECDHE-AES256-GCM; certificado válido hasta 2027-06-02 |
| Cliente sin permisos en admin y check-in | 403 |
| Supabase REST pública | `anon` sin USAGE en `db_*` |
| CloudAMQP | `amqps://` (TLS) |
| Bundle de Vercel | Sin secretos; sourcemap da 403; solo variables `VITE_API_URL` y `VITE_AFFILIATE_ID` |
| Logs (IAST) | Sin JWT, contraseñas, connection strings ni stacktraces; las API keys inválidas se truncan a 8 caracteres |
| Trazabilidad | `X-Correlation-Id` se propaga en HTTP saliente y en los CloudEvents (`correlation_id`); timeouts duros de 5 s y circuit breaker opossum |
| Fuzzing (191 peticiones, 6 endpoints POST) | Siempre 4xx con ProblemDetails, salvo 1 caso (I01) |

---

## Clasificación OWASP Top 10 2021
- A01 Broken Access Control: **4** hallazgos (D04, D05, D08, S08)
- A02 Cryptographic Failures: **3** hallazgos (D03, S03, S05)
- A03 Injection: **1** hallazgo (S06; validación laxa, sin inyección explotable)
- A04 Insecure Design: **1** hallazgo (S07)
- A05 Security Misconfiguration: **5** hallazgos (D06, D07, S04, I01, S09)
- A06 Vulnerable Components: **2** hallazgos (S01, S11)
- A07 Identification and Auth Failures: **3** hallazgos (D01, D02, S10)
- A08 Software and Data Integrity: **0** hallazgos
- A09 Security Logging Failures: **2** hallazgos (S02, I02)
- A10 SSRF: **0** hallazgos. Los webhooks aceptan una URL arbitraria, pero solo con rol admin; con D01 abierto eso se vuelve explotable, así que hay que revisarlo después de rotar las credenciales.
- Sin categoría (Info): 3 (D09, D10, S12)

## Veredicto de madurez
Escala Low / Medium / High / Excellent:
- **Código fuente: High.** Consultas parametrizadas, crypto correcta, ProblemDetails consistente y buena cobertura de pruebas unitarias. Falta tipar los DTO v3.
- **Dependencias: Low.** Nest 10 con 9 advisories high en runtime.
- **Autenticación y autorización: Low.** Credenciales de admin públicas y activas, sin rate limit en login, PII accesible a clientes y técnico con permiso de cancelación.
- **Transporte y cifrado: Medium.** TLS de la API sólido, pero HTTPS Only apagado, sin HSTS en la API y TLS a la BD sin verificación.
- **Observabilidad: Medium.** Correlation-id end-to-end, CloudEvents, outbox y logs limpios, pero la API key aparece en el log de arranque y el correlation-id no se sanitiza.
- **Configuración de infraestructura: Medium.** Supabase bien aislado y amqps, pero HTTPS Only apagado, sin headers, rol `postgres` y `synchronize` activo.

## Recomendaciones priorizadas para Reto 3
1. **(CRITICAL) D01:** rotar las contraseñas de admin, técnico y los clientes demo; quitarlas del README y del seed.
2. **(HIGH) D03:** activar HTTPS Only + TLS 1.2 mínimo en Azure.
3. **(HIGH) D02:** throttling de login con `@nestjs/throttler` + `trust proxy`.
4. **(HIGH) D04:** `@Roles('B2B','ADMIN','MANTENIMIENTO')` en `ClientesController`.
5. **(HIGH) S01:** `npm audit fix` ahora; migrar a Nest 11 al arrancar los microservicios.
6. **(MEDIUM)** D05 roles en cancel · S02 no loguear la API key y rotarla · D06/D07 helmet + headers en Vercel · D08 cerrar `/eventos` · S03 verificar el certificado de Supabase.
7. **(LOW)** DTOs v3 (S06), errores genéricos (I01), rate limit por IP real/Redis (S07), roles de BD por servicio sin RLS bypass (S08, encaja con Database-per-Service), `synchronize=false` + migraciones (S09), tokens cortos + refresh (S10), CORS sin comodines antes de salir de Azure App Service (S04), fallar sin `JWT_SECRET` (S05), sanitizar el correlation-id (I02).
8. **Antes de cerrar el Reto 3:** correr ZAP baseline y Nuclei (Docker encendido) y montar una BD de pruebas (`TEST_DATABASE_URL`) para que las 59 pruebas e2e corran en el IAST.

---

## Anexo — Comandos de remediación para Critical/High (NO ejecutados)

Los comandos son para **PowerShell** en `C:\Users\HP\Downloads\booking-rentafacil`. Revisa cada uno antes de correrlo.

### D01 — Rotar credenciales por defecto
Opción A: desde el panel web, en `/admin` → Usuarios → editar cada usuario → nueva contraseña.

Opción B: por API. `PUT /api/v1/admin/users/:id` acepta `password` (`users-admin.controller.ts:70`).
```powershell
$B = 'https://rentafacil-autos-api.azurewebsites.net/api/v1'
$login = @{ email = 'admin@rentafacil.ec'; password = Read-Host 'Password admin ACTUAL' } | ConvertTo-Json
$tok = (Invoke-RestMethod -Method Post -Uri "$B/auth/token" -ContentType 'application/json' -Body $login).access_token
$h = @{ Authorization = "Bearer $tok" }
$users = Invoke-RestMethod -Uri "$B/admin/users" -Headers $h
$users = if ($users.data) { $users.data } else { $users }
foreach ($u in $users) {
  $nueva = -join ((48..57 + 65..90 + 97..122) | Get-Random -Count 20 | ForEach-Object { [char]$_ }) + '!9a'
  $body = @{ first_name = $u.first_name; last_name = $u.last_name; email = $u.email; role = $u.role; phone = $u.phone; national_id = $u.national_id; password = $nueva } | ConvertTo-Json
  Invoke-RestMethod -Method Put -Uri "$B/admin/users/$($u.user_id)" -Headers $h -ContentType 'application/json' -Body $body | Out-Null
  "$($u.email) -> $nueva"   # guárdalas en tu gestor de contraseñas, NO en el repo
}
```
Si el PUT rechaza algún campo (400), quita del `$body` los que vengan vacíos.

Después edita `README.md:342-344` y `docs/FICHA_ACCESO_PROFESOR.md` para quitar las contraseñas, y en `seed.ts:240-244` reemplaza las literales por `process.env.SEED_ADMIN_PASSWORD` etc. Recuerda que el historial git las conserva, por eso lo que protege es la rotación.

### D02 — Rate limiting en `/auth/token`
```powershell
cd backend; npm install @nestjs/throttler@6.8.0
```
En el código:
- `common.module.ts`: `ThrottlerModule.forRoot([{ ttl: 60_000, limit: 5 }])`.
- `auth-demo.controller.ts:54`: `@UseGuards(ThrottlerGuard)` (con `@Throttle({ default: { limit: 5, ttl: 60_000 } })`) en `token()`.
- `main.ts`, después de crear la app: `(app.getHttpAdapter().getInstance() as any).set('trust proxy', 1);`

### D03 — HTTPS Only + TLS mínimo en Azure
```powershell
az login --tenant 54474fb3-6359-40c1-b726-5d56a7dd2976
az webapp update -g rg-rentafacil-autos-api -n rentafacil-autos-api --https-only true
az webapp config set -g rg-rentafacil-autos-api -n rentafacil-autos-api --min-tls-version 1.2 --ftps-state Disabled
curl.exe -s -o NUL -w "%{http_code} -> %{redirect_url}`n" http://rentafacil-autos-api.azurewebsites.net/api/v3/autos/health   # esperado: 301 -> https://...
```

### D04 — Restringir `/api/v3/clientes`
En `backend/src/modules/clientes/clientes.controller.ts`, después de la línea 28 (`@UseGuards(V3AuthGuard)`), agrega:
```ts
@Roles('B2B', 'ADMIN', 'MANTENIMIENTO')
```
`Roles` ya está importado (lo usa `ClientesAdminController`). Luego compila, prueba y despliega:
```powershell
cd backend; npm run build; npx jest --runInBand --selectProjects unit; python scripts/build-azure-zip.py
az webapp deploy -g rg-rentafacil-autos-api -n rentafacil-autos-api --src-path dist-azure.zip --type zip
```

### S01 — Dependencias
```powershell
cd backend; npm audit fix; npm audit --omit=dev
# Migración mayor planificada (rama aparte, correr toda la suite después):
git checkout -b chore/nest11
npm install @nestjs/core@11.2.12 @nestjs/common@11.2.12 @nestjs/platform-express@11.2.12 @nestjs/microservices@11.2.12 @nestjs/swagger@11.4.8 @nestjs/typeorm@11.0.3 @nestjs/jwt@11.0.2 @nestjs/config@4.0.4
npm install -D @nestjs/testing@11.2.12 @nestjs/cli@11.0.24 @nestjs/schematics@11.1.0
npm run build; npm test
```

---

## Evidencia cruda
| Archivo | Contenido |
|---|---|
| `docs/seguridad/sast-raw.txt` | npm audit, ESLint, Semgrep, Gitleaks y greps |
| `docs/seguridad/dast-raw.txt` | Peticiones y respuestas contra producción (tokens, cédulas y emails enmascarados) |
| `docs/seguridad/iast-raw.txt` | Suites de prueba, análisis de logs y las 191 líneas del fuzzing |
| `docs/seguridad/npm-audit-*.json`, `semgrep-*.json`, `gitleaks.json` (redactado), `eslint-security.txt`, `iast-e2e-log.txt` | Salida nativa de cada herramienta |
