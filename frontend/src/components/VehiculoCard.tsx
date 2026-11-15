import { Link } from 'react-router-dom';
import type { VehicleDetail } from '../types';
import { etiqueta } from '../utils/reservas';

export const ETIQUETA_CATEGORIA: Record<string, string> = {
  Compacto: 'Económico', Sedan: 'Sedán', SUV: 'SUV', Camioneta: 'Camioneta', Lujo: 'Premium',
};

/** Disponibilidad del auto para las fechas buscadas (POST /api/v3/autos/search). */
export interface DisponibilidadCard {
  disponible: boolean;
  motivo?: string | null;
  proxima?: string | null;
}

interface Props {
  vehiculo: VehicleDetail;
  precioTotal?: number;
  dias?: number;
  extraQuery?: string;
  disponibilidad?: DisponibilidadCard;
}

export const TOOLTIP_NO_DISPONIBLE = 'El auto no esta disponible para las fechas seleccionadas. Elige otras fechas.';

/** "Reservado del 2026-12-12 al 2026-12-13" -> "No disponible del 12/12/2026 al 13/12/2026". */
export function textoNoDisponible(motivo?: string | null): string {
  const m = /(\d{4}-\d{2}-\d{2}).*?(\d{4}-\d{2}-\d{2})/.exec(motivo ?? '');
  return m ? `No disponible del ${fechaDMY(m[1])} al ${fechaDMY(m[2])}` : 'No disponible en las fechas seleccionadas';
}
const fechaDMY = (iso: string) => iso.split('-').reverse().join('/');

export default function VehiculoCard({ vehiculo, precioTotal, dias, extraQuery, disponibilidad }: Props) {
  const url = `/vehiculos/${vehiculo.vehicle_id}${extraQuery ? `?${extraQuery}` : ''}`;
  const bloqueado = disponibilidad?.disponible === false;

  const tarjeta = (
      <div className="card veh-card" style={{
        overflow: 'hidden', display: 'flex', flexDirection: 'column', height: '100%', cursor: bloqueado ? 'default' : 'pointer',
      }}>
        <div style={{ aspectRatio: '16 / 10', overflow: 'hidden', background: 'var(--media-bg)', position: 'relative' }}>
          {vehiculo.main_image_url && (
            <img src={vehiculo.main_image_url} alt={`${vehiculo.make} ${vehiculo.model}`}
              style={{ width: '100%', height: '100%', objectFit: 'cover' }} loading="lazy" />
          )}
          <span style={{
            position: 'absolute', top: 12, left: 12, background: 'rgba(11,13,16,0.85)', color: '#fff',
            fontSize: '0.7rem', fontWeight: 700, letterSpacing: '0.08em', textTransform: 'uppercase',
            padding: '0.3rem 0.6rem', borderRadius: 6,
          }}>{ETIQUETA_CATEGORIA[vehiculo.car_type] || vehiculo.car_type}</span>
          {bloqueado && (
            <span role="status" style={{
              position: 'absolute', top: 12, right: 12, background: '#dc2626', color: '#fff',
              fontSize: '0.72rem', fontWeight: 700, padding: '0.3rem 0.6rem', borderRadius: 6, maxWidth: 'calc(100% - 110px)', textAlign: 'right',
            }}>{textoNoDisponible(disponibilidad?.motivo)}</span>
          )}
        </div>
        <div className="card-body" style={{ display: 'flex', flexDirection: 'column', gap: '0.6rem', flex: 1 }}>
          <div>
            <div style={{ fontWeight: 700, fontSize: '1.08rem' }}>
              {vehiculo.make} {vehiculo.model}
            </div>
            <div className="text-muted" style={{ fontSize: '0.85rem' }}>
              {vehiculo.year}{vehiculo.supplier?.name ? <> &middot; {vehiculo.supplier.name}</> : null}
            </div>
          </div>
          <div style={{ display: 'flex', gap: '0.4rem', flexWrap: 'wrap' }}>
            <Spec>{vehiculo.seats} pasajeros</Spec>
            <Spec>{etiqueta(vehiculo.transmission)}</Spec>
            <Spec>{etiqueta(vehiculo.fuel_type)}</Spec>
          </div>
          <div style={{
            marginTop: 'auto', paddingTop: '0.75rem',
            display: 'flex', alignItems: 'baseline', gap: '0.35rem',
            borderTop: '1px solid var(--border)', justifyContent: 'space-between', flexWrap: 'wrap',
          }}>
            <div>
              <span className="price">${Number(vehiculo.price_per_day).toFixed(2)}</span>
              <span className="text-muted" style={{ fontSize: '0.85rem' }}> / día</span>
            </div>
            {precioTotal !== undefined && dias !== undefined ? (
              <div className="text-muted" style={{ fontSize: '0.82rem' }}>
                Total {dias} {dias === 1 ? 'día' : 'días'}: <b style={{ color: 'var(--text)' }}>${precioTotal.toFixed(2)}</b>
              </div>
            ) : (
              <span style={{ fontSize: '0.85rem', fontWeight: 600, color: 'var(--text)' }}>Ver detalle &rarr;</span>
            )}
          </div>
          {disponibilidad && (
            <div style={{ display: 'grid', gap: '0.4rem' }}>
              {bloqueado && (
                <div className="text-muted" style={{ fontSize: '0.82rem' }}>
                  Proxima fecha libre: {disponibilidad.proxima ? fechaDMY(disponibilidad.proxima) : 'consultar'}
                </div>
              )}
              {bloqueado ? (
                <span title={TOOLTIP_NO_DISPONIBLE} style={{ display: 'block' }}>
                  <button type="button" className="btn btn-block" disabled aria-disabled="true" title={TOOLTIP_NO_DISPONIBLE}
                    style={{ background: '#9ca3af', color: '#fff', pointerEvents: 'none' }}>Reservar</button>
                </span>
              ) : (
                <span className="btn btn-success btn-block" aria-hidden="true">Reservar</span>
              )}
            </div>
          )}
        </div>
      </div>
  );

  // No disponible en esas fechas: la tarjeta se ve pero no navega al formulario de reserva
  if (bloqueado) {
    return <div className="veh-card-link" aria-label={`${vehiculo.make} ${vehiculo.model}: ${TOOLTIP_NO_DISPONIBLE}`} style={{ height: '100%' }}>{tarjeta}</div>;
  }
  return (
    <Link to={url} className="veh-card-link" style={{ textDecoration: 'none', color: 'inherit', height: '100%' }}>
      {tarjeta}
    </Link>
  );
}

function Spec({ children }: { children: React.ReactNode }) {
  return (
    <span className="spec">{children}</span>
  );
}
