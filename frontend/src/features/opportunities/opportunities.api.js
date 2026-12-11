import { apiRequest } from '../../core/http/api-client'

export const getOpportunities = ({ page = 1, pageSize = 8, q, ...filters } = {}) => {
  const search = new URLSearchParams({ page: String(page), pageSize: String(pageSize) })
  if (q?.trim()) search.set('q', q.trim())
  Object.entries(filters).forEach(([key, value]) => { if (value !== undefined && value !== null && value !== '') search.set(key, String(value)) })
  return apiRequest(`/oportunidades?${search}`, { includeMeta: true })
}
export const getTasks = (query = {}) => { const search = new URLSearchParams(); Object.entries(query).forEach(([key, value]) => { if (value !== undefined && value !== null && value !== '') search.set(key, String(value)) }); return apiRequest(`/tareas?${search}`) }
export const getTasksPage = (query = {}) => { const search = new URLSearchParams(); Object.entries(query).forEach(([key, value]) => { if (value !== undefined && value !== null && value !== '') search.set(key, String(value)) }); return apiRequest(`/tareas?${search}`, { includeMeta: true }) }
export const completeTask = (id) => apiRequest(`/tareas/${id}/completar`, { method: 'POST' })
export const cancelTask = (id) => apiRequest(`/tareas/${id}/cancelar`, { method: 'POST' })
export const getContacts = ({ q, noContactar, page = 1, pageSize = 12 } = {}) => { const search = new URLSearchParams({ page: String(page), pageSize: String(pageSize) }); if (q?.trim()) search.set('q', q.trim()); if (noContactar !== undefined) search.set('noContactar', String(noContactar)); return apiRequest(`/contactos?${search}`, { includeMeta: true }) }
export const setDoNotContact = (id, activo) => apiRequest(`/contactos/${id}/no-contactar`, { method: 'POST', body: { activo } })
export const updateContact = (id, contact) => apiRequest(`/contactos/${id}`, { method: 'PATCH', body: contact })
export const getContact = (id) => apiRequest(`/contactos/${id}`)
export const getApplications = () => apiRequest('/postulaciones')
export const getDashboardMetrics = (query = {}) => {
  const search = new URLSearchParams()
  if (query.desde) search.set('desde', query.desde)
  if (query.hasta) search.set('hasta', query.hasta)
  return apiRequest(`/metricas/dashboard${search.size ? `?${search}` : ''}`)
}
export const getAdvisorLoad = () => apiRequest('/asesores/carga')
export const assignOpportunities = (oportunidadIds, responsableId) => apiRequest('/oportunidades/asignar-lote', { method: 'POST', body: { oportunidadIds, responsableId } })
export const getOpportunity = (id) => apiRequest(`/oportunidades/${id}`)
export const getOpportunityDetail = (id) => apiRequest(`/oportunidades/${id}/detalle`)
export const getOpportunityInteractions = async (id) => {
  const interactions = await apiRequest(`/oportunidades/${id}/interacciones`)
  return (interactions ?? []).map((interaction) => ({
    ...interaction,
    tipoActividad: interaction.tipoActividad ?? 'GESTION',
  }))
}
export const getOpportunityTasks = (id) => apiRequest(`/oportunidades/${id}/tareas`)
export const getOpportunityHistory = async (id) => {
  const history = await apiRequest(`/oportunidades/${id}/historial`)
  return (history ?? []).map((event) => ({
    ...event,
    tipoEvento: event.tipoEvento ?? 'ACTUALIZACION',
  }))
}
export const registerInteraction = (id, body) => apiRequest(`/oportunidades/${id}/interacciones`, { method: 'POST', body })
export const scheduleOpportunityTask = (id, body) => apiRequest(`/oportunidades/${id}/tareas`, { method: 'POST', body })
export const registerConsultation = (body) => apiRequest('/oportunidades/registrar-consulta', { method: 'POST', body })
export const createApplication = (id, edicionId) => apiRequest(`/oportunidades/${id}/postulacion`, { method: 'POST', body: { edicionId } })
export const changeOpportunityStage = (id, etapa) => apiRequest(`/oportunidades/${id}/cambiar-etapa`, { method: 'POST', body: { etapa } })
export const closeOpportunity = (id, body) => apiRequest(`/oportunidades/${id}/cerrar`, { method: 'POST', body })
export const reopenOpportunity = (id) => apiRequest(`/oportunidades/${id}/reabrir`, { method: 'POST' })
