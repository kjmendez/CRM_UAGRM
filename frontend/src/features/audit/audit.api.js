import { apiRequest } from '../../core/http/api-client'

export const getAuditEvents = (query = {}) => {
  const search = new URLSearchParams()
  Object.entries(query).forEach(([key, value]) => { if (value !== undefined && value !== null && value !== '') search.set(key, String(value)) })
  return apiRequest(`/auditoria?${search}`, { includeMeta: true })
}
