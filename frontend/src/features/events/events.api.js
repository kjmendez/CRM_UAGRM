import { apiRequest } from '../../core/http/api-client'

export const getEvents = () => apiRequest('/eventos')
export const createEvent = (body) => apiRequest('/eventos', { method: 'POST', body })
export const updateEvent = (id, body) => apiRequest(`/eventos/${id}`, { method: 'PATCH', body })
export const getEventPerformance = (id) => apiRequest(`/eventos/${id}/rendimiento`)
