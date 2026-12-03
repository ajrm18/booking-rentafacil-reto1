# Reto 3 (RDA3): RentaFacil EC

**Autor:** Anthony Rosero · **Institución:** Pontificia Universidad Católica del Ecuador (PUCE)
**Materia:** Integración de Sistemas - Sexto Semestre · **Fecha:** diciembre de 2026

Índice de la entrega del Reto 3: la migración del marketplace de autos a una app móvil en Flutter y la documentación técnica final. El backend, el contrato v3, la integración con el Booking Central y el frontend web no cambiaron.

## Documentos de esta carpeta

| Archivo | Contenido |
|---|---|
| [ARQUITECTURA_FINAL_RDA3.pdf](ARQUITECTURA_FINAL_RDA3.pdf) | Documento final de arquitectura: C4, 9 esquemas, API Gateway, eventos y contratos, interoperabilidad, ESB frente a microservicios, integración de datos, resiliencia, seguridad, observabilidad, Flutter, despliegue, lecciones aprendidas y anexos (endpoints, pruebas y capturas de la app). |
| [GUIA_ESTUDIO_DEFENSA_RDA3.pdf](GUIA_ESTUDIO_DEFENSA_RDA3.pdf) | Guía para la defensa: 15 conceptos, 30 preguntas con respuesta, 5 diagramas de pizarra, números clave y guion de demo de 7 minutos. |
| [DIAGRAMAS_ARQUITECTURA_RDA3.pdf](DIAGRAMAS_ARQUITECTURA_RDA3.pdf) | Diagramas D1 a D10, uno por página, en blanco y negro. |
| [CHECKLIST_ENTREGABLES_RDA3.md](CHECKLIST_ENTREGABLES_RDA3.md) | Los 8 entregables oficiales con su estado y evidencia. |

## App móvil (`mobile_flutter/`)

- Flutter 3.50 / Dart 3.14, con el `pubspec.yaml` de la guía `docs/GUIA_MIGRACION_FLUTTER_SOCIOS_RDA3.md`.
- Rutas consumidas: `POST /api/v1/auth/token`, `GET /api/v3/autos`, `GET /autos/{id}`, `GET /autos/{id}/coberturas`, `POST /autos/orders/create`, `GET /autos/orders`, `GET /autos/orders/{id}` y `POST /autos/orders/{id}/cancel`.

### Compilar

```bash
cd mobile_flutter
flutter pub get
flutter analyze
flutter test
flutter build apk --release --dart-define=API_URL=https://rentafacil-autos-api.azurewebsites.net/api/v3
```

El APK queda en `mobile_flutter/build/app/outputs/flutter-apk/app-release.apk` (51,3 MB). No se versiona: `build/` y `*.apk` están en `.gitignore`.

### Instalar en Android

1. Copia `app-release.apk` al celular (cable USB, Google Drive o correo).
2. Ábrelo desde el gestor de archivos. Si Android lo pide, permite **Instalar apps desconocidas** para esa aplicación (Ajustes > Apps > Acceso especial > Instalar apps desconocidas).
3. Toca **Instalar** y luego **Abrir**. La app se llama **RentaFacil EC**.
4. Inicia sesión con una cuenta de cliente (las credenciales demo están en el `README.md` principal). Las cuentas de administrador o técnico se rechazan porque el panel admin sigue en la web.

Con `adb`: `adb install -r mobile_flutter/build/app/outputs/flutter-apk/app-release.apk`.

### Smoke test contra producción

```bash
cd mobile_flutter
dart run tool/smoke_produccion.dart <email-cliente> <contraseña> 2027-06-15 2027-06-17
```

Usa el mismo `ApiService` que la app. Inicia sesión, elige el vehículo más barato, reserva, reintenta con la misma Idempotency-Key (debe devolver el mismo PNR), lista Mis Reservas, cancela y verifica el estado final. Las credenciales se pasan por argumento y no están en el código.

Resultado del 2 de diciembre de 2026: PNR `RFTPS9KY`, order_id `69e98315-4e43-4454-abcd-436b85f1e9d7`, VEH-1001 Chevrolet Sail, 50 USD, cancelado con reembolso `REF-AUTO-796D8F` del 100 %.
