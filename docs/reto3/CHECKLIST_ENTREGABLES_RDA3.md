# Checklist de entregables del Reto 3 (RDA3)

**Proyecto:** RentaFacil EC, vertical de autos del Booking Prototipo
**Autor:** Anthony Rosero
**Institución:** Pontificia Universidad Católica del Ecuador (PUCE)
**Materia:** Integración de Sistemas - Sexto Semestre
**Fecha:** diciembre de 2026

Los ocho entregables vienen de la sección "Entregables del Reto 3" de *Proyecto de la asignatura.pdf*. La columna Evidencia indica dónde comprobar cada uno.

| # | Entregable oficial | Estado | Evidencia |
|---|---|---|---|
| 1 | Arquitectura final basada en microservicios | CUMPLIDO | `docs/reto3/ARQUITECTURA_FINAL_RDA3.pdf`, secciones 3 y 4 (C4 de contexto, contenedores y componentes; 9 esquemas Database-per-Service). Diagramas D1 a D4 en `DIAGRAMAS_ARQUITECTURA_RDA3.pdf`. |
| 2 | Integración completa operativa | CUMPLIDO | REST `/api/v3` con X-API-Key, CloudEvents por Outbox hacia `booking.events`, gRPC `PushStockUpdate` con fallback REST y check-in HTTP con Opossum. Arquitectura secciones 6, 7 y 9; `docs/integracion-booking.md`. |
| 3 | Frontend móvil del marketplace en Flutter o React Native | CUMPLIDO | `mobile_flutter/` (Flutter 3.50). Login, catálogo en vivo, detalle con fechas, reserva idempotente, voucher QR y Mis Reservas con cancelación de 24 h. `flutter analyze` sin observaciones; 13 pruebas en verde; APK de release de 51,3 MB. Smoke en producción: PNR `RFTPS9KY` creado y cancelado. |
| 4 | Sistema de administración operativo | CUMPLIDO | Panel web `/admin` en `https://booking-rentafacil-reto1.vercel.app/admin` (flota, mostrador, mantenimiento, salud y eventos). No se modificó en el Reto 3. |
| 5 | Despliegue público de la solución final | CUMPLIDO | API `https://rentafacil-autos-api.azurewebsites.net/api/v3` (Azure App Service B1), web en Vercel, Supabase, CloudAMQP y APK Android. Arquitectura sección 14 y diagrama D10. |
| 6 | Evidencia de seguridad, monitoreo, trazabilidad y resiliencia | CUMPLIDO | `docs/SEGURIDAD_AUDITORIA.md` (24 hallazgos, 10 remediados); Arquitectura secciones 10, 11 y 12 (Idempotency-Key, circuit breaker, Outbox, backoff, DLQ, X-Correlation-Id, `/autos/health`); 227 pruebas unitarias en verde (3 omitidas). |
| 7 | Documento final de arquitectura (arquitectura híbrida, diagrama de microservicios, API Gateway, eventos y contratos, interoperabilidad, resiliencia, lecciones aprendidas) | CUMPLIDO | `docs/reto3/ARQUITECTURA_FINAL_RDA3.pdf`: sección 3 (arquitectura híbrida), figuras 3 y 4 (microservicios), 5 (API Gateway), 6 (eventos y contratos), 7 (interoperabilidad), 10 (resiliencia) y 15 (lecciones aprendidas). |
| 8 | Presentación técnica y defensa final | PENDIENTE | Se prepara aparte. Insumos listos: `GUIA_ESTUDIO_DEFENSA_RDA3.pdf` (conceptos, 30 preguntas, diagramas de pizarra, cifras y guion de demo de 7 minutos) y `DIAGRAMAS_ARQUITECTURA_RDA3.pdf`. |

## Verificación antes de la defensa

- [ ] `GET https://rentafacil-autos-api.azurewebsites.net/api/v3/autos/health` responde HEALTHY y el circuit breaker está CLOSED.
- [ ] El APK está instalado en el celular de la demo y el login de cliente funciona.
- [ ] El panel `/admin` abre con la cuenta de administrador.
- [ ] `az webapp log tail` funciona (sesión de `az login` vigente) para mostrar el X-Correlation-Id.
- [ ] Las capturas del Anexo C están a mano como plan B si falla la red.

## Restricciones respetadas en el Reto 3

- Cero cambios en `backend/`, `frontend/` y `backend/contracts/autos-openapi-v3.yaml`.
- Sin re-despliegues ni migraciones; la integración con el Booking Central quedó intacta.
- La app no tiene carrito, datos simulados, panel admin ni BottomNavigationBar.
- El APK no contiene API keys, `service_role` ni secretos: usa el JWT del cliente.
