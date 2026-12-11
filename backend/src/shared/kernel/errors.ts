export abstract class AppError extends Error {
  abstract readonly status: number;
  abstract readonly code: string;

  protected constructor(message: string, readonly details?: unknown) {
    super(message);
    this.name = new.target.name;
  }
}

export class ValidationError extends AppError {
  readonly status = 422;
  readonly code = 'VALIDACION';
}

export class UnauthorizedError extends AppError {
  readonly status = 401;
  readonly code = 'NO_AUTENTICADO';

  constructor() {
    super('Se requiere una sesión válida.');
  }
}

export class ForbiddenError extends AppError {
  readonly status = 403;
  readonly code = 'PROHIBIDO';

  constructor() {
    super('No tiene permiso para realizar esta acción.');
  }
}

export class NotFoundError extends AppError {
  readonly status = 404;
  readonly code = 'NO_ENCONTRADO';

  constructor(resource: string) {
    super(`${resource} no existe.`);
  }
}

export class ConflictError extends AppError {
  readonly status = 409;

  constructor(readonly code: string, message: string, details?: unknown) {
    super(message, details);
  }
}

export class DomainRuleError extends AppError {
  readonly status = 422;

  constructor(readonly code: string, message: string) {
    super(message);
  }
}

export class ServiceUnavailableError extends AppError {
  readonly status = 503;
  readonly code = 'SERVICIO_NO_DISPONIBLE';

  constructor() {
    super('La base de datos no está configurada.');
  }
}

interface PgError {
  code?: string;
  constraint?: string;
  message?: string;
}

const uniqueErrors: Record<string, [string, string]> = {
  uk_contactos_celular: ['CONTACTO_CELULAR_DUPLICADO', 'Ya existe un contacto con ese celular.'],
  uk_contactos_correo: ['CONTACTO_CORREO_DUPLICADO', 'Ya existe un contacto con ese correo.'],
  uk_oportunidad_abierta: [
    'OPORTUNIDAD_ABIERTA_DUPLICADA',
    'El contacto ya tiene una oportunidad abierta en ese programa.',
  ],
  uk_usuarios_correo: ['USUARIO_CORREO_DUPLICADO', 'Ya existe un usuario con ese correo.'],
};

export function mapPgError(error: unknown): AppError | null {
  if (typeof error !== 'object' || error === null || !('code' in error)) return null;
  const pgError = error as PgError;

  if (pgError.code === '23505') {
    const [code, message] = uniqueErrors[pgError.constraint ?? ''] ?? [
      'REGISTRO_DUPLICADO',
      'El registro ya existe.',
    ];
    return new ConflictError(code, message);
  }
  if (pgError.code === '23514') {
    if (pgError.message?.startsWith('Debe indicar el motivo de pérdida')) {
      return new DomainRuleError('MOTIVO_PERDIDA_REQUERIDO', pgError.message);
    }
    return new DomainRuleError('RESTRICCION_VIOLADA', 'Los datos incumplen una regla del sistema.');
  }
  if (pgError.code === '23503') {
    return new DomainRuleError('REFERENCIA_INVALIDA', 'Una referencia no existe o está inactiva.');
  }
  if (pgError.code === '23001') {
    return new DomainRuleError('REGISTRO_INMUTABLE', 'El registro es de solo lectura.');
  }
  return null;
}
