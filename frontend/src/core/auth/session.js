import { apiRequest } from '../http/api-client'

const apiScope = (import.meta.env.VITE_API_BASE_URL ?? '/api/v1').replace(/[^a-z0-9]/gi, '_')
const STORAGE_KEY = `crm.auth.session.${apiScope}`
let session = null
const listeners = new Set()
let refreshInFlight = null

const notify = () => listeners.forEach((listener) => listener())
const isExpired = (token) => {
  try { return JSON.parse(atob(token.split('.')[1].replace(/-/g, '+').replace(/_/g, '/'))).exp * 1000 <= Date.now() } catch { return true }
}

export const subscribeToSession = (listener) => { listeners.add(listener); return () => listeners.delete(listener) }
export const getSession = () => session
export const getAccessToken = () => session?.accessToken
export const hasSession = () => Boolean(session && (session.refreshToken || !isExpired(session.accessToken)))
export const clearSession = () => { session = null; sessionStorage.removeItem(STORAGE_KEY); notify() }

export async function signIn({ correo, password }) {
  const result = await apiRequest('/auth/login', { method: 'POST', body: { correo, password }, auth: false })
  session = { accessToken: result.accessToken, refreshToken: result.refreshToken, usuario: result.usuario }
  sessionStorage.setItem(STORAGE_KEY, JSON.stringify(session))
  notify()
  return session
}

export async function initializeSession() {
  try {
    if (!session) session = JSON.parse(sessionStorage.getItem(STORAGE_KEY) ?? 'null')
    if (!session?.accessToken) return false
    if (isExpired(session.accessToken) && !await refreshSession()) return false
    const usuario = await apiRequest('/auth/me')
    session = { ...session, usuario }
    sessionStorage.setItem(STORAGE_KEY, JSON.stringify(session))
    notify()
    return true
  } catch { clearSession(); return false }
}

export async function refreshSession() {
  if (refreshInFlight) return refreshInFlight
  refreshInFlight = (async () => {
  const active = session ?? JSON.parse(sessionStorage.getItem(STORAGE_KEY) ?? 'null')
  if (!active?.refreshToken) { clearSession(); return false }
  try {
    const base = (import.meta.env.VITE_API_BASE_URL ?? '/api/v1').replace(/\/$/, '')
    const response = await fetch(`${base}/auth/refresh`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ refreshToken: active.refreshToken }) })
    if (!response.ok) throw new Error('refresh failed')
    const result = (await response.json()).data
    session = { accessToken: result.accessToken, refreshToken: result.refreshToken, usuario: result.usuario }
    sessionStorage.setItem(STORAGE_KEY, JSON.stringify(session)); notify(); return true
  } catch { clearSession(); return false }
  })()
  try { return await refreshInFlight } finally { refreshInFlight = null }
}

export async function signOut() {
  const refreshToken = session?.refreshToken
  clearSession()
  if (refreshToken) await apiRequest('/auth/cerrar-sesion', { method: 'POST', auth: false, body: { refreshToken } }).catch(() => {})
}
