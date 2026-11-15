# Pruebas automatizadas con Coeficiente de Kappa de Cohen

Script independiente que ejecuta las pruebas existentes del backend y mide el **grado de acuerdo**
entre lo que realmente pasa en la corrida y lo que se esperaba, corregido por el acuerdo al azar.
No modifica el backend ni el frontend.

| Archivo | Rol |
|---|---|
| `backend/scripts/run-kappa-tests.mjs` | Ejecuta las suites, calcula Kappa, imprime y guarda el reporte |
| `backend/scripts/expected-results.json` | Evaluador B: resultado esperado (`pass`/`fail`) de cada prueba |
| `backend/logs/kappa-report-YYYY-MM-DD.json` | Histórico de cada corrida (la carpeta `logs/` se crea sola) |

## Cómo correrlo

```bash
cd backend
npm run test:kappa                 # corre las pruebas y compara contra expected-results.json
npm run test:kappa -- --update     # regenera expected-results.json con todas las pruebas actuales
```

Para incluir las pruebas e2e/integración que usan base de datos, exporte antes una BD **desechable**
(nunca la de producción; ver `test/setup-env.ts`):

```bash
TEST_DATABASE_URL=postgres://usuario:clave@localhost:5432/rentafacil_test npm run test:kappa
```

Sin `TEST_DATABASE_URL` esas suites se reportan como `skip` y no entran al cálculo.

## Qué ejecuta

1. `npm run test:unit -- --json` (proyecto Jest `unit`, `test/unit/**/*.spec.ts`)
2. `npm run test:e2e -- --json` (proyecto Jest `e2e`, `test/e2e/**/*.e2e-spec.ts`)

El backend no tiene un script `test:integration` separado: las pruebas que levantan servicios
reales de integración (gRPC, RabbitMQ, notificación HTTP al Booking y contrato OpenAPI, es decir,
archivos cuyo nombre contiene `grpc`, `rabbitmq`, `booking-notifier` o `contrato`) se reportan en la
capa **Integration**. El resto se reporta como **Unit** o **E2E** según su proyecto Jest.

## Los dos evaluadores

- **Evaluador A (ejecutor real):** el resultado que reporta Jest para cada prueba: `pass` o `fail`.
- **Evaluador B (esperado):** el valor de esa prueba en `expected-results.json`.

La clave de cada prueba es `ruta/del/archivo > nombre completo del test`. Si el archivo no existe,
la primera corrida lo crea con todas las pruebas en `pass`. Si una prueba **debe** fallar (p. ej. un
bug conocido documentado), cambie su valor a `"fail"`.

Reglas del cálculo:

- Las pruebas `skip` no se comparan.
- Una prueba que está en `expected-results.json` pero ya no se ejecutó cuenta como `fail` del
  ejecutor, así que es un desacuerdo.
- Las pruebas nuevas que no tienen resultado esperado se listan aparte y no entran al Kappa. Use
  `--update` para incluirlas.

## Fórmula

```
k = (Po - Pe) / (1 - Pe)

Po = acuerdos / N                                 (proporción de acuerdo observado)
Pe = pA(pass)·pB(pass) + pA(fail)·pB(fail)        (acuerdo esperado al azar)
```

`pA(pass)` es la proporción de pruebas que el ejecutor reportó como `pass`, y `pB(pass)` la de las
esperadas como `pass`.

**Caso límite:** cuando todas las pruebas pasan y todas se esperaban en `pass`, ambos evaluadores
usan una sola categoría. Entonces `Pe = 1` y la fórmula queda `0/0`. En ese caso el script reporta
`k = 1.000` porque el acuerdo es total (`Po = 1`). Si `Pe = 1` y `Po < 1`, reporta `k = 0`.

## Interpretación

| Kappa | Acuerdo |
|---|---|
| > 0.80 | casi perfecto |
| 0.61 – 0.80 | sustancial |
| 0.41 – 0.60 | moderado |
| < 0.40 | pobre |

**Exit code:** `0` si `k >= 0.80` y `1` si `k < 0.80`, para usarlo como gate en CI/CD.

## Ejemplo de salida

```
=== KAPPA TEST REPORT ===
Fecha: 2026-11-15 08:59:40
Suites ejecutadas:
  - Unit:        198 pass / 0 fail / 3 skip
  - Integration: 18 pass / 0 fail / 2 skip
  - E2E:         0 pass / 0 fail / 57 skip
Total: 216 pass / 0 fail / 62 skip

Pruebas comparadas (ejecutadas con resultado esperado): 216
Acuerdo observado (Po): 1.000
Acuerdo esperado al azar (Pe): 1.000
COEFICIENTE DE KAPPA: 1.000
...
RESULTADO: casi perfecto
============================
```

Esta corrida fue local, sin `TEST_DATABASE_URL`, y por eso las e2e aparecen como `skip`.

El JSON del histórico incluye además la matriz de confusión
(`pass_pass`, `pass_fail`, `fail_pass`, `fail_fail`), la lista de desacuerdos, las pruebas
faltantes, las nuevas y el resultado de cada prueba.
