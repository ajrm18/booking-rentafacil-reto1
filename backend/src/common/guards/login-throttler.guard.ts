import { ExecutionContext, HttpException, HttpStatus, Injectable } from '@nestjs/common';
import { ThrottlerGuard } from '@nestjs/throttler';
import { correlationIdDe } from '../correlation';

/**
 * D02 (auditoria de seguridad): rate limit de POST /api/v1/auth/token por IP real del cliente.
 * Detras del proxy de Azure (trust proxy = 1) req.ip puede llegar como "ip:puerto"; sin quitar el
 * puerto cada conexion nueva tendria su propio contador y el limite no serviria.
 */
export function ipSinPuerto(ip: string | undefined): string {
  const v = String(ip ?? '').trim();
  const v4 = /^(\d{1,3}(?:\.\d{1,3}){3}):\d+$/.exec(v);
  if (v4) return v4[1];
  const v6 = /^\[([^\]]+)\](?::\d+)?$/.exec(v);
  return v6 ? v6[1] : v;
}

export const RETRY_AFTER_LOGIN_S = 60;

/** Problem Details completo (RFC 7807) que el filtro global envia tal cual, sin recortar campos. */
export class ProblemaCompletoException extends HttpException {
  readonly problemaCompleto = true;
}

@Injectable()
export class LoginThrottlerGuard extends ThrottlerGuard {
  protected async getTracker(req: Record<string, any>): Promise<string> {
    return ipSinPuerto(req.ip);
  }

  protected async throwThrottlingException(context: ExecutionContext): Promise<void> {
    const req = context.switchToHttp().getRequest();
    context.switchToHttp().getResponse().setHeader('Retry-After', String(RETRY_AFTER_LOGIN_S));
    throw new ProblemaCompletoException({
      type: 'https://rentafacil.ec/errors/rate-limit',
      title: 'Too Many Requests',
      status: HttpStatus.TOO_MANY_REQUESTS,
      detail: `Too many authentication attempts. Try again in ${RETRY_AFTER_LOGIN_S} seconds.`,
      code: 'RATE_LIMIT_EXCEEDED',
      correlation_id: correlationIdDe(req) || null,
      instance: req.originalUrl ?? req.url,
      timestamp: new Date().toISOString(),
    }, HttpStatus.TOO_MANY_REQUESTS);
  }
}
