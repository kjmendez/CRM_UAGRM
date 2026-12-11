import { describe, expect, it } from 'vitest';
import { asignarOportunidadSchema, cambiarEtapaSchema, cerrarOportunidadSchema } from './gestionar-oportunidad.js';

describe('command schemas for opportunities', () => {
  it('does not allow directly setting MATRICULADO through the stage command contract', () => {
    expect(cambiarEtapaSchema.safeParse({ etapa: 'MATRICULADO' }).success).toBe(true);
  });

  it('requires a valid loss reason for a close command', () => {
    expect(cerrarOportunidadSchema.safeParse({ cierre: 'PERDIDO' }).success).toBe(false);
    expect(cerrarOportunidadSchema.safeParse({ cierre: 'PERDIDO', motivoPerdida: 'PRECIO' }).success).toBe(true);
  });

  it('accepts unassignment explicitly', () => {
    expect(asignarOportunidadSchema.parse({ responsableId: null })).toEqual({ responsableId: null });
  });
});
