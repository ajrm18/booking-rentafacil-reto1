#!/usr/bin/env node
/**
 * Reporte de pruebas con COEFICIENTE DE KAPPA DE COHEN (RentaFacil EC — Reto 2).
 *
 * No toca el backend ni el frontend: ejecuta las suites que ya existen y compara dos "evaluadores":
 *   - Evaluador A: el ejecutor real (Jest) -> pass / fail de cada prueba
 *   - Evaluador B: el resultado ESPERADO de scripts/expected-results.json
 *   k = (Po - Pe) / (1 - Pe)
 *
 * Uso:   npm run test:kappa              (corre las pruebas y compara)
 *        npm run test:kappa -- --update  (regenera expected-results.json con la corrida actual)
 * Salida: reporte en consola + logs/kappa-report-YYYY-MM-DD.json. Exit 0 si kappa >= 0.80; 1 si no.
 * Detalle: docs/PRUEBAS_KAPPA.md
 */
import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join, relative, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const EXPECTED = join(ROOT, 'scripts', 'expected-results.json');
const LOGS = join(ROOT, 'logs');
const UMBRAL = 0.8;
const UPDATE = process.argv.includes('--update');

/**
 * Capas. Jest tiene 2 proyectos (unit, e2e); las pruebas que levantan servicios reales de
 * integracion (gRPC, RabbitMQ, notificacion HTTP al Booking, contrato OpenAPI) se reportan como
 * "Integration" aunque vivan en cualquiera de los dos proyectos.
 */
const SUITES = [
  { proyecto: 'unit', script: 'test:unit' },
  { proyecto: 'e2e', script: 'test:e2e' },
];
const ES_INTEGRACION = /(grpc|rabbitmq|booking-notifier|contrato)/i;

const pad = (n) => String(n).padStart(2, '0');
const ahora = new Date();
const fechaLocal = `${ahora.getFullYear()}-${pad(ahora.getMonth() + 1)}-${pad(ahora.getDate())}`;
const fechaHora = `${fechaLocal} ${pad(ahora.getHours())}:${pad(ahora.getMinutes())}:${pad(ahora.getSeconds())}`;

mkdirSync(LOGS, { recursive: true });

// ─── 1) Ejecutar las suites con salida JSON estructurada ────────────────────────────────────────
const resultados = []; // { id, capa, actual: pass|fail|skip }
for (const s of SUITES) {
  const salida = join(LOGS, `.kappa-${s.proyecto}.json`);
  rmSync(salida, { force: true });
  console.log(`> npm run ${s.script} -- --json --outputFile=${relative(ROOT, salida)}`);
  const r = spawnSync('npm', ['run', s.script, '--', '--json', `--outputFile=${salida}`], {
    cwd: ROOT, stdio: ['ignore', 'ignore', 'inherit'], shell: process.platform === 'win32',
  });
  if (!existsSync(salida)) {
    console.error(`No se genero el JSON de Jest para ${s.proyecto} (exit ${r.status}).`);
    process.exit(2);
  }
  const json = JSON.parse(readFileSync(salida, 'utf8'));
  rmSync(salida, { force: true });
  for (const archivo of json.testResults ?? []) {
    const rel = relative(ROOT, archivo.name ?? archivo.testFilePath ?? '').split(sep).join('/');
    const capa = ES_INTEGRACION.test(rel) ? 'Integration' : s.proyecto === 'unit' ? 'Unit' : 'E2E';
    for (const a of archivo.assertionResults ?? []) {
      const actual = a.status === 'passed' ? 'pass' : a.status === 'failed' ? 'fail' : 'skip';
      resultados.push({ id: `${rel} > ${a.fullName ?? a.title}`, capa, actual });
    }
    // Un archivo que no compila / falla al cargar no tiene assertionResults: cuenta como 1 fallo
    if (!(archivo.assertionResults ?? []).length && archivo.status === 'failed') {
      resultados.push({ id: `${rel} > (suite no pudo ejecutarse)`, capa, actual: 'fail' });
    }
  }
}

// ─── 2) Resultados esperados (evaluador B) ──────────────────────────────────────────────────────
let esperados;
if (!existsSync(EXPECTED) || UPDATE) {
  esperados = Object.fromEntries(resultados.map((r) => [r.id, 'pass']));
  writeFileSync(EXPECTED, `${JSON.stringify({
    descripcion: 'Resultado esperado (pass/fail) de cada prueba: evaluador B del coeficiente de Kappa (scripts/run-kappa-tests.mjs).',
    generado: fechaHora,
    tests: esperados,
  }, null, 2)}\n`);
  console.log(`\n${UPDATE ? 'Regenerado' : 'Creado'} ${relative(ROOT, EXPECTED)} con ${resultados.length} pruebas esperadas como "pass".`);
} else {
  esperados = JSON.parse(readFileSync(EXPECTED, 'utf8')).tests ?? {};
}

// ─── 3) Kappa de Cohen sobre {pass, fail} ───────────────────────────────────────────────────────
// Se comparan las pruebas ejecutadas (no skip) que tienen resultado esperado. Las que estaban en
// expected-results.json y ya no se ejecutaron cuentan como "fail" del ejecutor (desacuerdo).
const pares = [];
const actualPorId = new Map(resultados.map((r) => [r.id, r]));
for (const r of resultados) {
  if (r.actual === 'skip' || !(r.id in esperados)) continue;
  pares.push({ id: r.id, a: r.actual, b: esperados[r.id] === 'fail' ? 'fail' : 'pass' });
}
const faltantes = Object.keys(esperados).filter((id) => !actualPorId.has(id));
for (const id of faltantes) pares.push({ id, a: 'fail', b: esperados[id] === 'fail' ? 'fail' : 'pass' });
const nuevos = resultados.filter((r) => r.actual !== 'skip' && !(r.id in esperados)).map((r) => r.id);

const n = pares.length;
const cuenta = (f) => pares.filter(f).length;
const Po = n ? cuenta((p) => p.a === p.b) / n : 0;
const pA = n ? cuenta((p) => p.a === 'pass') / n : 0;
const pB = n ? cuenta((p) => p.b === 'pass') / n : 0;
const Pe = pA * pB + (1 - pA) * (1 - pB);
// Si Pe = 1 (ambos evaluadores usaron una sola categoria) la formula queda 0/0: acuerdo total -> 1
const kappa = n === 0 ? 0 : Pe === 1 ? (Po === 1 ? 1 : 0) : (Po - Pe) / (1 - Pe);

const interpretacion = (k) => (k > 0.8 ? 'casi perfecto' : k > 0.6 ? 'sustancial' : k > 0.4 ? 'moderado' : 'pobre');

// ─── 4) Reporte ────────────────────────────────────────────────────────────────────────────────
const porCapa = {};
for (const capa of ['Unit', 'Integration', 'E2E']) {
  const rs = resultados.filter((r) => r.capa === capa);
  porCapa[capa] = { pass: rs.filter((r) => r.actual === 'pass').length, fail: rs.filter((r) => r.actual === 'fail').length, skip: rs.filter((r) => r.actual === 'skip').length };
}
const total = Object.values(porCapa).reduce((t, c) => ({ pass: t.pass + c.pass, fail: t.fail + c.fail, skip: t.skip + c.skip }), { pass: 0, fail: 0, skip: 0 });
const f3 = (x) => x.toFixed(3);
const linea = (nombre, c) => `  - ${`${nombre}:`.padEnd(13)}${c.pass} pass / ${c.fail} fail / ${c.skip} skip`;
const desacuerdos = pares.filter((p) => p.a !== p.b);

console.log(`
=== KAPPA TEST REPORT ===
Fecha: ${fechaHora}
Suites ejecutadas:
${linea('Unit', porCapa.Unit)}
${linea('Integration', porCapa.Integration)}
${linea('E2E', porCapa.E2E)}
Total: ${total.pass} pass / ${total.fail} fail / ${total.skip} skip

Pruebas comparadas (ejecutadas con resultado esperado): ${n}
Acuerdo observado (Po): ${f3(Po)}
Acuerdo esperado al azar (Pe): ${f3(Pe)}
COEFICIENTE DE KAPPA: ${f3(kappa)}

Interpretacion:
  > 0.80: acuerdo casi perfecto
  0.61-0.80: acuerdo sustancial
  0.41-0.60: acuerdo moderado
  < 0.40: acuerdo pobre

RESULTADO: ${interpretacion(kappa)}
============================`);
if (desacuerdos.length) {
  console.log(`\nDesacuerdos (${desacuerdos.length}):`);
  for (const d of desacuerdos.slice(0, 30)) console.log(`  [real=${d.a} esperado=${d.b}] ${d.id}`);
}
if (nuevos.length) console.log(`\n${nuevos.length} prueba(s) nueva(s) sin resultado esperado (no entran al Kappa). Ejecute "npm run test:kappa -- --update" para incluirlas.`);
if (total.skip) console.log(`\nNota: ${total.skip} prueba(s) omitidas (las e2e/BD requieren TEST_DATABASE_URL; ver test/setup-env.ts).`);

const reporte = {
  fecha: fechaHora,
  suites: porCapa,
  total,
  comparadas: n,
  Po: Number(f3(Po)), Pe: Number(f3(Pe)), kappa: Number(f3(kappa)),
  interpretacion: interpretacion(kappa),
  umbral: UMBRAL,
  aprobado: kappa >= UMBRAL,
  matriz: {
    pass_pass: cuenta((p) => p.a === 'pass' && p.b === 'pass'),
    pass_fail: cuenta((p) => p.a === 'pass' && p.b === 'fail'),
    fail_pass: cuenta((p) => p.a === 'fail' && p.b === 'pass'),
    fail_fail: cuenta((p) => p.a === 'fail' && p.b === 'fail'),
    leyenda: 'real_esperado',
  },
  desacuerdos: desacuerdos.map((d) => ({ test: d.id, real: d.a, esperado: d.b })),
  faltantes,
  nuevos,
  resultados,
};
const archivo = join(LOGS, `kappa-report-${fechaLocal}.json`);
writeFileSync(archivo, `${JSON.stringify(reporte, null, 2)}\n`);
console.log(`\nReporte JSON: ${relative(ROOT, archivo)}`);

process.exit(kappa >= UMBRAL ? 0 : 1);
