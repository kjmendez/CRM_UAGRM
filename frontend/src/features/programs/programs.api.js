import { apiRequest } from '../../core/http/api-client'

export const getPrograms = () => apiRequest('/programas')
export const createProgram = (body) => apiRequest('/programas', { method: 'POST', body })
export const updateProgram = (id, body) => apiRequest(`/programas/${id}`, { method: 'PATCH', body })
export const getEditions = (id) => apiRequest(`/programas/${id}/ediciones`)
export const createEdition = (id, body) => apiRequest(`/programas/${id}/ediciones`, { method: 'POST', body })
