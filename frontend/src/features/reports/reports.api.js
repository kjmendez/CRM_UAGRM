import { apiRequest } from '../../core/http/api-client'

export const getAdmissionsReport = (query = {}) => {
  const search = new URLSearchParams()
  if (query.desde) search.set('desde', query.desde)
  if (query.hasta) search.set('hasta', query.hasta)
  const suffix = search.size ? `?${search}` : ''
  return apiRequest(`/reportes/admisiones${suffix}`)
}
