# CRM Postgrado — API

Base inicial del backend del CRM. Esta entrega implementa la infraestructura Fastify/TypeScript, autenticación JWT, catálogos de lectura, listado de oportunidades con alcance del asesor, y el registro transaccional de consultas (contacto + oportunidad).

## Requisitos

- Node.js 22+
- PostgreSQL 14+

## Desarrollo local

```powershell
npm install
Copy-Item .env.example .env
# Ajusta DATABASE_URL y JWT_ACCESS_SECRET en .env
npm run db:migrate
npm run db:seed:dev
npm run db:bootstrap-admin
npm run dev
```

La carga de datos de ejemplo está protegida para ejecutarse solo con `NODE_ENV=development`.
Para crear el primer administrador, define `ADMIN_EMAIL`, `ADMIN_NAME` y `ADMIN_PASSWORD` en el entorno antes de ejecutar `npm run db:bootstrap-admin`. La contraseña debe tener entre 10 y 72 caracteres. El comando no imprime la contraseña.

La migración inicial es aditiva y vive en `db/migrations/`; no edites una migración aplicada. Los catálogos de sistema incluidos cubren las entidades del flujo comercial implementado.

## Rutas iniciales

- `GET /health/live` y `GET /health/ready`
- `POST /api/v1/auth/login`, `GET /api/v1/auth/me`
- `GET /api/v1/catalogos`
- `GET /api/v1/oportunidades` y `GET /api/v1/oportunidades/:id`
- `POST /api/v1/oportunidades/registrar-consulta`, `/:id/cambiar-etapa`, `/:id/cerrar`, `/:id/reabrir`, `/:id/asignar` y `/:id/tomar`
- `GET/POST /api/v1/oportunidades/:id/interacciones` y `POST /api/v1/oportunidades/:id/tareas`
- `GET /api/v1/tareas`, `POST /api/v1/tareas/:id/completar` y `POST /api/v1/tareas/:id/cancelar`

Las rutas de negocio requieren JWT Bearer. Las respuestas de error usan `application/problem+json`. El `401` de login es intencionalmente genérico. Las operaciones de escritura del CRM configuran `app.usuario_id` dentro de la transacción para conservar la identidad del actor en los triggers.

## Validación

```powershell
npm run typecheck
npm test
npm run build
```

El alcance aún no cubre toda la documentación adjunta: faltan los módulos de seguimiento completo, admisiones/matrículas, administración, marketing/reportes, auditoría y la aplicación web.
