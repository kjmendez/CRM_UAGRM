import { useState } from 'react'
import { getSession } from '../../core/auth/session'
import { ApiError } from '../../core/http/api-client'
import { changePassword } from './account.api'
import './account.css'

export default function AccountPage() {
  const user = getSession()?.usuario
  const [form, setForm] = useState({ passwordActual: '', passwordNueva: '', confirmacion: '' })
  const [message, setMessage] = useState('')
  const [error, setError] = useState('')
  const [saving, setSaving] = useState(false)
  const submit = async (event) => { event.preventDefault(); setError(''); setMessage(''); if (form.passwordNueva !== form.confirmacion) { setError('La confirmación no coincide con la nueva contraseña.'); return } setSaving(true); try { await changePassword({ passwordActual: form.passwordActual, passwordNueva: form.passwordNueva }); setForm({ passwordActual: '', passwordNueva: '', confirmacion: '' }); setMessage('La contraseña se actualizó correctamente.') } catch (cause) { setError(cause instanceof ApiError ? cause.message : 'No fue posible actualizar la contraseña.') } finally { setSaving(false) } }
  return <section className="dashboard-content account-page"><div className="page-heading"><p className="eyebrow">Cuenta</p><h1>Mi perfil</h1><p>Gestiona el acceso a tu cuenta institucional.</p></div><div className="dashboard-grid"><article className="panel-card account-summary"><span className="account-avatar">{user?.nombreCompleto?.charAt(0) ?? 'U'}</span><div><h2>{user?.nombreCompleto ?? 'Usuario'}</h2><p>{user?.correo}</p><span className="status-pill">{user?.rol?.replaceAll('_', ' ')}</span></div></article><form className="panel-card account-form" onSubmit={submit}><header className="panel-heading"><div><h2>Cambiar contraseña</h2><p>Usa una contraseña de al menos 10 caracteres.</p></div></header><label>Contraseña actual<input autoComplete="current-password" required type="password" value={form.passwordActual} onChange={(event) => setForm({ ...form, passwordActual: event.target.value })} /></label><label>Nueva contraseña<input autoComplete="new-password" minLength="10" required type="password" value={form.passwordNueva} onChange={(event) => setForm({ ...form, passwordNueva: event.target.value })} /></label><label>Confirmar nueva contraseña<input autoComplete="new-password" minLength="10" required type="password" value={form.confirmacion} onChange={(event) => setForm({ ...form, confirmacion: event.target.value })} /></label>{error && <p className="notice" role="alert">{error}</p>}{message && <p className="account-success" role="status">{message}</p>}<button className="primary-button" disabled={saving} type="submit">{saving ? 'Actualizando…' : 'Actualizar contraseña'}</button></form></div></section>
}
