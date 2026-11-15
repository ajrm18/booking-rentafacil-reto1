import { HttpException } from '@nestjs/common';
import { randomUUID } from 'crypto';
import { CatalogoV2Service } from '../../src/modules/autos-v2/catalogo-v2.service';
import { ReservasV3Service, respuestaCancelacion, ventanaCancelacion } from '../../src/modules/autos-v3/reservas-v3.service';
import { conRangoV3, conStockV3, disponibilidadEnRango, sumarDias } from '../../src/modules/autos-v3/v3';

/**
 * Ajustes finales pre-defensa:
 *  1) un auto reservado NO desaparece del catalogo / busqueda v3: se marca disponible_en_rango
 *  2) cancelacion v3 con plazo de 24 h, 409 ORDER_ALREADY_DELIVERED y respuesta canonica
 */

const orden = (pickup: string, dropoff: string, extra: Record<string, any> = {}) => ({
  order_id: randomUUID(), locator: 'RFDEC2026', vehicle_id: 'VEH-1010', status: 'CONFIRMED',
  checkin_devolucion_at: null, returned_at: null, checkin_entrega_at: null, checkin_digital_at: null,
  route_details: { pickup: { datetime: `${pickup}T15:00:00.000Z` }, dropoff: { datetime: `${dropoff}T15:00:00.000Z` } },
  owner_sub: 'b2b:booking-prototipo', total_price: 135, currency: 'USD', fk_cliente: null, refund_id: null, cancelled_at: null,
  ...extra,
}) as any;

// ═══════════════════════════════════════════════════════════════════════════
//  AJUSTE 1 — disponible_en_rango
// ═══════════════════════════════════════════════════════════════════════════

describe('Ajuste final 1: disponibilidadEnRango (VEH-1010 reservado del 12 al 13 de diciembre)', () => {
  const reserva = [orden('2026-12-12', '2026-12-13')];

  it('10-11 dic -> disponible', () => {
    expect(disponibilidadEnRango(reserva, '2026-12-10', '2026-12-11'))
      .toEqual({ disponible_en_rango: true, motivo_no_disponible: null, proxima_fecha_disponible: null });
  });

  it('12-13 dic -> no disponible, motivo y proxima fecha 14 dic', () => {
    expect(disponibilidadEnRango(reserva, '2026-12-12', '2026-12-13')).toEqual({
      disponible_en_rango: false, motivo_no_disponible: 'Reservado del 2026-12-12 al 2026-12-13', proxima_fecha_disponible: '2026-12-14',
    });
  });

  it('14-15 dic -> disponible', () => {
    expect(disponibilidadEnRango(reserva, '2026-12-14', '2026-12-15').disponible_en_rango).toBe(true);
  });

  it('reservas encadenadas: la proxima fecha salta hasta la primera ventana libre de la misma duracion', () => {
    const r = disponibilidadEnRango([orden('2026-12-12', '2026-12-13'), orden('2026-12-15', '2026-12-16')], '2026-12-12', '2026-12-13');
    // 14 dic + 1 dia (14-15) choca con 15-16 -> 17 dic
    expect(r.proxima_fecha_disponible).toBe('2026-12-17');
  });

  it('ordenes canceladas o devueltas no bloquean', () => {
    expect(disponibilidadEnRango([orden('2026-12-12', '2026-12-13', { status: 'CANCELLED' })], '2026-12-12', '2026-12-13').disponible_en_rango).toBe(true);
    expect(disponibilidadEnRango([orden('2026-12-12', '2026-12-13', { returned_at: new Date() })], '2026-12-12', '2026-12-13').disponible_en_rango).toBe(true);
  });

  it('sumarDias cruza meses y anios', () => {
    expect(sumarDias('2026-12-31', 1)).toBe('2027-01-01');
  });

  it('conRangoV3: el auto no disponible sigue en la lista pero con stock 0', () => {
    const card = (id: string, extra: any) => ({ vehicle_id: id, precio_diario: 135, estado: 'DISPONIBLE', ...extra });
    const r = conRangoV3(conStockV3({ data: [card('VEH-1010', { disponible_en_rango: false }), card('VEH-1011', { disponible_en_rango: true })] }));
    expect(r.data).toHaveLength(2);
    expect(r.data[0]).toMatchObject({ vehicle_id: 'VEH-1010', disponible_en_rango: false, status: 'RESERVADO', available_units: 0, stock: 0 });
    expect(r.data[1]).toMatchObject({ vehicle_id: 'VEH-1011', disponible_en_rango: true, status: 'DISPONIBLE', available_units: 1 });
  });
});

describe('Ajuste final 1: CatalogoV2Service en modo v3 (porRango)', () => {
  const vehiculo = (id: string, precio: number) => ({
    vehicle_id: id, make: 'Chevrolet', model: 'Spark GT', year: 2024, car_type: 'Compacto', price_per_day: precio, transmission: 'manual',
    fuel_type: 'gasolina', seats: 5, doors: 4, bag_capacity: 2, air_conditioning: true, status: 'AVAILABLE', images: [],
    depot: { name: 'Quito', city: 'Quito' }, supplier: { name: 'RentaFacil' },
  });
  // 12 autos: VEH-1010 es el 11 por precio (antes el limite por defecto de 10 lo dejaba fuera)
  const flota = Array.from({ length: 12 }, (_, i) => vehiculo(i === 10 ? 'VEH-1010' : `VEH-20${String(i).padStart(2, '0')}`, 20 + i * 10));

  const qb = () => {
    const q: any = {};
    for (const m of ['leftJoinAndSelect', 'orderBy', 'addOrderBy', 'where', 'andWhere', 'select']) q[m] = jest.fn(() => q);
    q.take = jest.fn((n: number) => { q.n = n; return q; });
    q.getMany = jest.fn(async () => flota.slice(0, q.n));
    q.getManyAndCount = jest.fn(async () => [flota.slice(0, q.n), flota.length]);
    q.getRawMany = jest.fn(async () => [{ city: 'Quito' }]);
    return q;
  };
  const svc = (ordenes: any[]) => new CatalogoV2Service(
    { createQueryBuilder: qb } as any,
    { createQueryBuilder: qb } as any,
    { find: async () => ordenes } as any,
    { liberarCooldownsVencidos: async () => 0 } as any,
  );
  const reservas = [orden('2026-12-12', '2026-12-13')];
  const pedido = (pickup_date?: string, dropoff_date?: string) => ({
    pickup_location: 'Quito', pickup_date, dropoff_date, pickup_time: '10:00', dropoff_time: '10:00',
  });

  it('GET /api/v3/autos sin ?limit devuelve los 12 (VEH-1010 incluido)', async () => {
    const r = await svc(reservas).listar({}, { porRango: true });
    expect(r.data).toHaveLength(12);
    expect(r.data.map((v) => v.vehicle_id)).toContain('VEH-1010');
  });

  it('/api/v2 conserva su limite por defecto de 10', async () => {
    expect((await svc([]).listar({})).limit).toBe(10);
  });

  it('search SIN fechas -> todos los autos, sin filtro de disponibilidad', async () => {
    const r: any = await svc(reservas).buscar({ pickup_location: 'Quito' }, { porRango: true });
    expect(r.data).toHaveLength(12);
    expect(r.metadata).toMatchObject({ sin_fechas: true, total_results: 12 });
    expect(r.data.find((v: any) => v.vehicle_id === 'VEH-1010').disponible_en_rango).toBeNull();
  });

  it.each([
    ['2026-12-10', '2026-12-11', true],
    ['2026-12-12', '2026-12-13', false],
    ['2026-12-14', '2026-12-15', true],
  ])('search %s..%s -> VEH-1010 aparece con disponible_en_rango=%s', async (desde, hasta, esperado) => {
    const r: any = await svc(reservas).buscar(pedido(desde, hasta), { porRango: true });
    expect(r.data).toHaveLength(12);
    const v = r.data.find((x: any) => x.vehicle_id === 'VEH-1010');
    expect(v.disponible_en_rango).toBe(esperado);
    if (!esperado) expect(v).toMatchObject({ motivo_no_disponible: 'Reservado del 2026-12-12 al 2026-12-13', proxima_fecha_disponible: '2026-12-14' });
    expect(r.metadata.total_disponibles_en_rango).toBe(esperado ? 12 : 11);
  });
});

// ═══════════════════════════════════════════════════════════════════════════
//  AJUSTE 2 — cancelacion con plazo de 24 h
// ═══════════════════════════════════════════════════════════════════════════

function servicio(o: any) {
  const v2 = {
    buscarOrden: jest.fn().mockResolvedValue(o),
    cancelar: jest.fn().mockImplementation(async (id: string) => ({
      order_id: id, pnr: o.locator, status: 'CANCELLED', auto_id: o.vehicle_id,
      refund: { refund_id: 'REF-AUTO-ABC123', amount: 135, currency: 'USD', percentage: 100, status: 'PROCESSED' },
      inventory_restoration: { status: 'RESTORED', vehicle_id: o.vehicle_id, new_state: 'DISPONIBLE' },
      message: 'Orden de renta cancelada exitosamente. Vehículo liberado y reembolso procesado.',
    })),
  };
  const svc = new ReservasV3Service(v2 as any, {} as any, {} as any, { findOne: jest.fn().mockResolvedValue(o) } as any, {} as any, {} as any);
  return { svc, v2 };
}
const ctx = () => ({ auth: { sub: 'b2b:booking-prototipo', rol: 'B2B', scopes: [] }, idempotencyKey: '', correlationId: 'c1', origen: 'BOOKING' }) as any;
// pickup de las ordenes de prueba: 2026-12-12T15:00Z
const AHORA_LEJOS = new Date('2026-12-01T10:00:00Z');
const AHORA_CERCA = new Date('2026-12-12T00:00:00Z'); // faltan 15 h

describe('Ajuste final 2: POST /api/v3/autos/orders/{id}/cancel', () => {
  it('ventanaCancelacion calcula las horas restantes hasta pickup_date + pickup_time', () => {
    expect(ventanaCancelacion(orden('2026-12-12', '2026-12-13'), AHORA_CERCA)).toEqual({ permitido: false, pickup_datetime: '2026-12-12T15:00:00.000Z', horas_restantes: 15 });
    expect(ventanaCancelacion(orden('2026-12-12', '2026-12-13'), new Date('2026-12-11T15:00:00Z')).permitido).toBe(true); // justo 24 h
    expect(ventanaCancelacion(orden('2026-12-12', '2026-12-13'), new Date('2026-12-13T00:00:00Z')).permitido).toBe(false); // ya paso
  });

  it('cancelacion normal (>= 24 h) -> 200 con refund + inventory_restoration canonicos', async () => {
    const o = orden('2026-12-12', '2026-12-13');
    const { svc, v2 } = servicio(o);
    const r: any = await svc.cancelar(o.locator, { reason: 'ok' }, ctx(), AHORA_LEJOS);
    expect(v2.cancelar).toHaveBeenCalledTimes(1);
    expect(r).toMatchObject({
      order_id: o.order_id, pnr: o.locator, status: 'CANCELLED', auto_id: 'VEH-1010',
      refund: {
        refund_id: expect.stringMatching(/^REF-AUTO-/), amount: 135, currency: 'USD', percentage: 100, status: 'PROCESSED',
        message: 'Reembolso total de renta procesado sin penalizacion (Saga Pattern).',
      },
      inventory_restoration: { status: 'RESTORED', vehicle_id: 'VEH-1010', new_state: 'DISPONIBLE', message: 'Vehiculo reincorporado a flota disponible para renta.' },
      message: 'Orden de renta cancelada exitosamente. Vehículo liberado y reembolso procesado.',
    });
  });

  it('menos de 24 h -> 409 CANCELLATION_WINDOW_EXPIRED con pickup_datetime y horas_restantes', async () => {
    const o = orden('2026-12-12', '2026-12-13');
    const { svc, v2 } = servicio(o);
    try { await svc.cancelar(o.locator, {}, ctx(), AHORA_CERCA); fail('debio lanzar'); } catch (e: any) {
      expect(e).toBeInstanceOf(HttpException);
      expect(e.getStatus()).toBe(409);
      expect(e.getResponse()).toEqual({
        type: 'https://rentafacil.ec/errors/outside-cancellation-window', title: 'Cancelacion Fuera de Plazo', status: 409,
        detail: 'La cancelacion y reembolso solo estan permitidos con al menos 24 horas de anticipacion a la fecha y hora de recogida.',
        code: 'CANCELLATION_WINDOW_EXPIRED', pickup_datetime: '2026-12-12T15:00:00.000Z', horas_restantes: 15,
      });
    }
    expect(v2.cancelar).not.toHaveBeenCalled();
  });

  it.each([
    ['checkin_entrega_at', { checkin_entrega_at: new Date() }],
    ['checkin_devolucion_at', { checkin_devolucion_at: new Date() }],
  ])('despues de entregado (%s) -> 409 ORDER_ALREADY_DELIVERED (antes que el plazo de 24 h)', async (_k, extra) => {
    const o = orden('2026-12-12', '2026-12-13', extra);
    const { svc, v2 } = servicio(o);
    try { await svc.cancelar(o.locator, {}, ctx(), AHORA_CERCA); fail('debio lanzar'); } catch (e: any) {
      expect(e.getStatus()).toBe(409);
      expect(e.getResponse()).toMatchObject({ code: 'ORDER_ALREADY_DELIVERED', title: 'Cancelacion No Permitida', type: 'https://rentafacil.ec/errors/already-delivered' });
    }
    expect(v2.cancelar).not.toHaveBeenCalled();
  });

  it('ya CANCELLED -> 200 con el estado actual, sin volver a reembolsar', async () => {
    const o = orden('2026-12-12', '2026-12-13', { status: 'CANCELLED', refund_id: 'REF-AUTO-PREVIO', cancelled_at: new Date('2026-12-01T00:00:00Z') });
    const { svc, v2 } = servicio(o);
    const r: any = await svc.cancelar(o.locator, {}, ctx(), AHORA_CERCA);
    expect(v2.cancelar).not.toHaveBeenCalled();
    expect(r).toMatchObject({ status: 'CANCELLED', refund: { refund_id: 'REF-AUTO-PREVIO', percentage: 100 }, inventory_restoration: { status: 'RESTORED' } });
    expect(respuestaCancelacion(o).refund.amount).toBe(135);
  });
});
