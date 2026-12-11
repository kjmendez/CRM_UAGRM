import { describe, expect, it } from 'vitest';
import { programarTareaSchema, registrarInteraccionSchema } from './registrar-interaccion.js';

describe('follow-up command schemas', () => {
  it('validates an interaction with an optional next task', () => {
    const result = registrarInteraccionSchema.safeParse({
      tipoActividad: 'WHATSAPP', direccion: 'SALIENTE', observaciones: 'Se envió información.',
      fechaInteraccion: '2026-11-15T14:30:00Z',
      proximoSeguimiento: { fechaProgramada: '2026-11-18T15:00:00Z', descripcion: 'Consultar dudas' },
    });
    expect(result.success).toBe(true);
  });

  it('rejects a task without a description', () => {
    expect(programarTareaSchema.safeParse({ fechaProgramada: '2026-11-18T15:00:00Z', descripcion: '' }).success).toBe(false);
  });
});
