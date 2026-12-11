import { apiRequest } from '../../core/http/api-client'

export const getSegments = () => apiRequest('/segmentos')
export const createSegment = (body) => apiRequest('/segmentos', { method: 'POST', body })
export const deleteSegment = (id) => apiRequest(`/segmentos/${id}`, { method: 'DELETE' })
export const getSegmentContacts = (id) => apiRequest(`/segmentos/${id}/contactos`)
export const getPrograms = () => apiRequest('/programas')
export const getSources = () => apiRequest('/fuentes')
