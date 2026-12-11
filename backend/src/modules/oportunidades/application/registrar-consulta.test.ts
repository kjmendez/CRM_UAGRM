import { describe, expect, it } from 'vitest';
import { registrarConsultaSchema } from './registrar-consulta.js';

describe('registrarConsultaSchema', () => {
  it('requires at least one contact identifier', () => {
    const result = registrarConsultaSchema.safeParse({
      contacto: { nombres: 'Ana', apellidos: 'Pérez' },
      oportunidad: { programaId: 1, fuenteId: 1 },
    });
    expect(result.success).toBe(false);
  });

  it('accepts a contact identified by email and applies the default priority', () => {
    const result = registrarConsultaSchema.safeParse({
      contacto: { nombres: ' Ana ', apellidos: 'Pérez', correo: 'ana@example.com' },
      oportunidad: {
        programaId: 1,
        edicionId: null,
        programaAlternativoId: null,
        modalidadInteres: 'HIBRIDA',
        fuenteId: 1,
        campanaId: null,
        utm: { source: 'facebook', medium: 'cpc', campaign: 'mba_q1', content: null },
      },
    });
    expect(result.success).toBe(true);
    if (result.success) {
      expect(result.data.contacto.nombres).toBe('Ana');
      expect(result.data.oportunidad.prioridad).toBe('MEDIA');
    }
  });

  it('rejects unknown fields instead of silently dropping unsupported input', () => {
    const result = registrarConsultaSchema.safeParse({
      contacto: { nombres: 'Ana', apellidos: 'Pérez', celular: '71234567' },
      oportunidad: { programaId: 1, fuenteId: 1, asignarA: 15 },
    });
    expect(result.success).toBe(false);
  });
});
