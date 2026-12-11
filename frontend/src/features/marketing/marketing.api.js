import { apiRequest } from '../../core/http/api-client'

export const getCampaigns = () => apiRequest('/campanas')
export const getSources = () => apiRequest('/fuentes')
export const createCampaign = (body) => apiRequest('/campanas', { method: 'POST', body })
export const updateCampaign = (id, body) => apiRequest(`/campanas/${id}`, { method: 'PATCH', body })
export const getCampaignPerformance = (id) => apiRequest(`/campanas/${id}/rendimiento`)
export const getSourcePerformance = () => apiRequest('/fuentes/rendimiento')
