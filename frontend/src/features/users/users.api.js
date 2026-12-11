import { apiRequest } from '../../core/http/api-client'

export const getUsers = () => apiRequest('/usuarios')
export const createUser = (body) => apiRequest('/usuarios', { method: 'POST', body })
export const updateUser = (id, body) => apiRequest(`/usuarios/${id}`, { method: 'PATCH', body })
