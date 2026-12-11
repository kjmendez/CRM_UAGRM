export const roles = ['ADMIN', 'DIRECTOR', 'ASESOR_COMERCIAL', 'MARKETING'] as const;
export type Rol = (typeof roles)[number];

export interface Actor {
  usuarioId: number;
  rol: Rol;
}
