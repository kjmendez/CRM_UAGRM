import { useState } from 'react'
import { Navigate, useLocation, useNavigate } from 'react-router-dom'
import wordmarkOnSlate from '../../assets/brand/official/logo_horizontal_blanco_transparente.png'
import shieldOnLight from '../../assets/brand/official/isotipo_escudo_transparente.png'
import loginHero from '../../assets/brand/crm-login-hero.png'
import { hasSession, signIn } from '../../core/auth/session'
import { apiRequest, ApiError } from '../../core/http/api-client'
import { AppIcon } from '../../shared/icons/AppIcon'

export default function LoginPage() {
  const navigate = useNavigate(); const location = useLocation(); const [correo, setCorreo] = useState(''); const [password, setPassword] = useState(''); const [passwordVisible, setPasswordVisible] = useState(false); const [error, setError] = useState(''); const [notice, setNotice] = useState(''); const [loading, setLoading] = useState(false); const [recovering, setRecovering] = useState(false)
  if (hasSession()) return <Navigate to="/dashboard" replace />
  const submit = async (event) => { event.preventDefault(); setError(''); if (!correo.trim() || !password) { setError('Completa tu correo y contraseña.'); return } setLoading(true); try { await signIn({ correo: correo.trim(), password }); navigate(location.state?.from ?? '/dashboard', { replace: true }) } catch (cause) { setError(cause instanceof ApiError ? cause.message : 'No fue posible conectar con el servidor.') } finally { setLoading(false) } }
  const requestReset = async (event) => { event.preventDefault(); setError(''); setNotice(''); if (!correo.trim()) { setError('Ingresa tu correo institucional.'); return } setLoading(true); try { await apiRequest('/auth/recuperar-contrasena', { method: 'POST', auth: false, body: { correo: correo.trim() } }); setNotice('Si la cuenta existe, recibirás instrucciones para restablecer la contraseña.') } catch (cause) { setError(cause instanceof ApiError ? cause.message : 'No fue posible solicitar la recuperación.') } finally { setLoading(false) } }
  const toggleRecovery = () => { setRecovering((value) => !value); setError(''); setNotice('') }

  return <main className="login-page login-page--academic">
    <aside className="login-showcase" style={{ '--login-hero': `url(${loginHero})` }}><div className="login-showcase__shade" /><div className="login-showcase__content"><img className="login-showcase__logo" src={wordmarkOnSlate} alt="UAGRM Business School" /><div className="login-showcase__message"><p className="eyebrow">Portal de admisiones</p><h1>Experiencia de posgrado, desde el primer contacto.</h1><p>Oportunidades, postulaciones y seguimiento académico en un solo espacio.</p></div><p className="login-showcase__footer">Facultad de Ciencias Económicas y Empresariales</p></div></aside>
    <section className="login-panel"><form onSubmit={recovering ? requestReset : submit} noValidate>
      <header className="login-brand"><img className="login-shield" src={shieldOnLight} alt="UAGRM Business School" /></header>
      <div className="login-form__body">
        <div className="login-form__intro"><p className="eyebrow">{recovering ? 'Recuperar acceso' : 'Bienvenido'}</p><h2>{recovering ? 'Restablece tu acceso' : 'Inicia sesión'}</h2><p className="muted">{recovering ? 'Te enviaremos instrucciones si el correo está registrado.' : 'Ingresa con las credenciales asignadas a tu cuenta.'}</p></div>
        <div className="login-form__fields"><div className={`login-field ${correo ? 'login-field--filled' : ''}`}><AppIcon className="login-field__icon" name="email" size={19} /><label className="login-field__label" htmlFor="login-email">Correo electrónico</label><input id="login-email" type="email" autoComplete="email" placeholder=" " value={correo} onChange={(event) => setCorreo(event.target.value)} /></div>{!recovering && <div className={`login-field ${password ? 'login-field--filled' : ''}`}><AppIcon className="login-field__icon" name="lock" size={19} /><label className="login-field__label" htmlFor="login-password">Contraseña</label><input id="login-password" type={passwordVisible ? 'text' : 'password'} autoComplete="current-password" placeholder=" " value={password} onChange={(event) => setPassword(event.target.value)} /><button aria-label={passwordVisible ? 'Ocultar contraseña' : 'Mostrar contraseña'} className="login-field__visibility" onClick={() => setPasswordVisible((visible) => !visible)} type="button"><AppIcon name={passwordVisible ? 'eye-off' : 'eye'} size={19} /></button></div>}</div>
        {error && <p className="notice" role="alert">{error}</p>}{notice && <p className="success-notice" role="status">{notice}</p>}
      </div>
      <footer className="login-form__footer"><button className="primary-button" disabled={loading} type="submit">{loading ? 'Procesando…' : recovering ? 'Enviar instrucciones' : 'Ingresar'}</button><button className="table-action" onClick={toggleRecovery} type="button">{recovering ? 'Volver al inicio de sesión' : 'Olvidé mi contraseña'}</button><p>Acceso exclusivo para personal autorizado.</p></footer>
    </form></section>
  </main>
}
