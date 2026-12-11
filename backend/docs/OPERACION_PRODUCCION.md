# Operación de producción

## Variables requeridas

Configure `DATABASE_URL`, `JWT_ACCESS_SECRET` (mínimo 32 caracteres), `CORS_ORIGIN`,
`JWT_REFRESH_TTL`, `PASSWORD_RESET_TTL`, `DOCUMENT_STORAGE_PATH` y `LOG_LEVEL`.
En producción use un origen HTTPS único para CORS y un volumen persistente para documentos.
No incluya secretos en imágenes, repositorios ni registros.

## Despliegue

El pool de PostgreSQL se controla con `DATABASE_POOL_MAX`,
`DATABASE_IDLE_TIMEOUT_MS` y `DATABASE_CONNECTION_TIMEOUT_MS`. El API devuelve
`X-Request-Id` en cada respuesta y registra solicitudes que tardan 500 ms o más,
lo que permite correlacionar un incidente con los logs centralizados.

1. Ejecute `npm ci` y `npm run build`.
2. Ejecute `npm run db:migrate` una sola vez por despliegue antes de iniciar réplicas.
3. Inicie `node dist/src/main.js`; compruebe `/health/live` y `/health/ready`.
4. Configure retención de logs estructurados, alertas para errores 5xx y disponibilidad de
   base de datos, y una copia diaria cifrada de PostgreSQL con restauración verificada.

## Seguridad y continuidad

El API aplica Helmet, CORS explícito y rate limiting global y reforzado para login. Los
refresh tokens y los tokens de recuperación sólo se almacenan como hashes; su rotación,
revocación individual y revocación total se exponen mediante `/api/v1/auth`.
Programe la limpieza de tokens/sesiones vencidos y pruebe periódicamente una restauración
de respaldo y el procedimiento de revocación de sesiones.
