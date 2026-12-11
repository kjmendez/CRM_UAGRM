import { apiRequest } from '../../core/http/api-client'

export const getApplications = (filters = {}) => { const query = new URLSearchParams(Object.entries(filters).filter(([, value]) => value !== '' && value != null)).toString(); return apiRequest(query ? `/postulaciones?${query}` : '/postulaciones') }
export const getApplicationByOpportunity = (opportunityId) => apiRequest(`/postulaciones/oportunidad/${opportunityId}`)
export const getApplicationDocuments = (applicationId) => apiRequest(`/postulaciones/${applicationId}/documentos`)
export const setApplicationDocument = (applicationId, tipoDocumento, body) => apiRequest(`/postulaciones/${applicationId}/documentos/${tipoDocumento}`, { method: 'PUT', body })
export const verifyApplicationDocument = (applicationId, tipoDocumento, verificado) => apiRequest(`/postulaciones/${applicationId}/documentos/${tipoDocumento}/verificar`, { method: 'PATCH', body: { verificado } })
export const updateApplication = (applicationId, body) => apiRequest(`/postulaciones/${applicationId}`, { method: 'PATCH', body })
export const uploadApplicationDocument = (applicationId, tipoDocumento, file) => { const body = new FormData(); body.append('file', file); return apiRequest(`/postulaciones/${applicationId}/documentos/${tipoDocumento}/archivo`, { method: 'POST', body }) }
