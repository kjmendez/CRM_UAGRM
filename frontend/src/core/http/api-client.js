import { getAccessToken, refreshSession } from '../auth/session'

const API_BASE_URL = (import.meta.env.VITE_API_BASE_URL ?? '/api/v1').replace(/\/$/, '')

export class ApiError extends Error {
  constructor(status, message, code) {
    super(message)
    this.name = 'ApiError'
    this.status = status
    this.code = code
  }
}

async function parseResponse(response, includeMeta) {
  if (response.status === 204) return undefined
  const payload = await response.json().catch(() => null)
  if (!response.ok) {
    throw new ApiError(response.status, payload?.detail ?? 'No se pudo completar la operación.', payload?.title)
  }
  return includeMeta ? { data: payload?.data, meta: payload?.meta } : payload?.data
}

export async function apiRequest(path, { body, auth = true, headers, includeMeta = false, retried = false, ...options } = {}) {
  const requestHeaders = new Headers(headers)
  const isFormData = typeof FormData !== 'undefined' && body instanceof FormData
  if (body !== undefined && !isFormData) requestHeaders.set('Content-Type', 'application/json')
  const token = auth ? getAccessToken() : undefined
  if (auth && !token) throw new ApiError(401, 'La sesión no es válida o expiró.', 'NO_AUTORIZADO')
  if (token) requestHeaders.set('Authorization', `Bearer ${token}`)
  const response = await fetch(`${API_BASE_URL}${path}`, {
    ...options,
    headers: requestHeaders,
    body: body === undefined ? undefined : isFormData ? body : JSON.stringify(body),
  })
  if (auth && response.status === 401 && !retried) {
    if (await refreshSession()) return apiRequest(path, { body, auth, headers, includeMeta, retried: true, ...options })
    if (typeof window !== 'undefined' && window.location.pathname !== '/login') window.location.assign('/login')
  }
  return parseResponse(response, includeMeta)
}
