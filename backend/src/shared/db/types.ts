import type { ColumnType, Generated } from 'kysely';

type Timestamp = ColumnType<Date, Date | string, Date | string>;

export interface DB {
  usuarios: {
    usuarioId: Generated<number>;
    nombreCompleto: string;
    correo: string;
    telefono: string | null;
    passwordHash: string;
    rolId: number;
    activo: boolean;
    ultimoAcceso: Timestamp | null;
    fechaCreacion: Generated<Timestamp>;
  };
  contactos: {
    contactoId: Generated<number>;
    nombres: string;
    apellidos: string;
    celularWhatsapp: string | null;
    celularNormalizado: Generated<string | null>;
    correo: string | null;
    profesion: string | null;
    empresa: string | null;
    ciudad: string | null;
    noContactar: boolean;
    fechaNoContactar: Timestamp | null;
    notas: string | null;
    creadoPorUsuarioId: number | null;
    fechaCreacion: Generated<Timestamp>;
  };
  oportunidades: {
    oportunidadId: Generated<number>;
    contactoId: number;
    programaId: number;
    fuenteId: number;
    responsableId: number | null;
    prioridadId: number;
    estadoEmbudoId: number;
    estadoCierreId: number;
    motivoPerdidaId: number | null;
    consultaInicial: string | null;
    estaAbierta: Generated<boolean>;
    fechaAsignacion: Timestamp | null;
    fechaPrimerContacto: Timestamp | null;
    fechaUltimoContacto: Timestamp | null;
    fechaProximoSeguimiento: Timestamp | null;
    fechaCierre: Timestamp | null;
    fechaCreacion: Generated<Timestamp>;
  };
  programasAcademicos: {
    programaId: Generated<number>;
    codigo: string;
    nombrePrograma: string;
    tipoProgramaId: number;
    modalidadId: number;
    descripcion: string | null;
    activo: boolean;
    fechaCreacion: Generated<Timestamp>;
  };
  fuentesMarketing: {
    fuenteId: Generated<number>;
    nombreFuente: string;
    tipoFuenteId: number;
    activo: boolean;
    fechaCreacion: Generated<Timestamp>;
  };
  conceptos: {
    conceptoId: Generated<number>;
    codigo: number;
    secuencia: number;
    clave: string;
    descripcion: string;
    color: string | null;
    activo: boolean;
    esSistema: boolean;
  };
  catalogos: {
    catalogoId: number;
    nombre: string;
    editable: boolean;
  };
}
