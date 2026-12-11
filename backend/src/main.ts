import 'dotenv/config';
import { createApp, generateFollowUpNotifications } from './app.js';
import { loadConfig } from './config/env.js';
import { createDatabase } from './shared/db/client.js';

const config = loadConfig();
const { db, close } = createDatabase(config);
const app = await createApp({ config, db });
const notificationTimer = setInterval(() => { void generateFollowUpNotifications(db).catch((error) => app.log.error({ err: error }, 'No fue posible generar notificaciones de seguimiento')); }, 15 * 60 * 1000);
void generateFollowUpNotifications(db).catch((error) => app.log.error({ err: error }, 'No fue posible generar notificaciones de seguimiento'));

try {
  await app.listen({ host: '0.0.0.0', port: config.PORT });
} catch (error) {
  app.log.error({ err: error }, 'No fue posible iniciar la API');
  await app.close();
  await close();
  process.exitCode = 1;
}

const shutdown = async () => {
  clearInterval(notificationTimer);
  await app.close();
  await close();
};

process.once('SIGINT', () => void shutdown());
process.once('SIGTERM', () => void shutdown());
