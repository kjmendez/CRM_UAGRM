import { apiRequest } from '../../core/http/api-client'

export const changePassword = (body) => apiRequest('/auth/cambiar-contrasena', { method: 'POST', body })
