import { describe, expect, it } from 'vitest';
import { mapPgError } from './errors.js';

describe('mapPgError', () => {
  it('maps database uniqueness constraints to stable API conflicts', () => {
    expect(mapPgError({ code: '23505', constraint: 'uk_oportunidad_abierta' })).toMatchObject({
      status: 409,
      code: 'OPORTUNIDAD_ABIERTA_DUPLICADA',
    });
  });

  it('does not expose raw database errors for unknown constraints', () => {
    const mapped = mapPgError({ code: '23514', message: 'sensitive SQL detail' });
    expect(mapped?.message).not.toContain('sensitive SQL detail');
  });

  it('leaves unrelated errors unmapped', () => {
    expect(mapPgError(new Error('unexpected'))).toBeNull();
  });
});
