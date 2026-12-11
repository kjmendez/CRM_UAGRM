import { apiRequest } from '../../core/http/api-client'

export const getAlerts = () => apiRequest('/alertas')
export const getNotifications = () => apiRequest('/notificaciones')
export const markNotificationRead = (id) => apiRequest(`/notificaciones/${id}/leida`, { method: 'POST' })
