import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { ApiError } from '../../core/http/api-client'
import { getAlerts } from './alerts.api'
import './alerts.css'

const dateFormat = new Intl.DateTimeFormat('es-BO', { dateStyle: 'medium', timeStyle: 'short' })

export default function AlertsPage() {
  const [alerts, setAlerts] = useState([]); const [loading, setLoading] = useState(true); const [error, setError] = useState('')
  const load = () => { setLoading(true); setError(''); getAlerts().then((data) => setAlerts(data ?? [])).catch((cause) => setError(cause instanceof ApiError ? cause.message : 'No fue posible cargar las alertas.')).finally(() => setLoading(false)) }
  useEffect(() => { const timer = setTimeout(load, 0); return () => clearTimeout(timer) }, [])
  const overdue = alerts.filter((alert) => alert.vencida); const upcoming = alerts.filter((alert) => !alert.vencida)
  const renderItems = (items, empty) => items.length ? <div className="task-list panel-card">{items.map((alert) => <div className="task-item" key={alert.id}><span className={`task-dot ${alert.vencida ? 'task-dot--overdue' : ''}`} /><div><strong>{alert.descripcion}</strong><p>{alert.contacto} · {alert.programa}</p><small>{dateFormat.format(new Date(alert.fechaProgramada))}</small></div><Link className="table-action" to={`/dashboard/oportunidades?busqueda=${encodeURIComponent(alert.contacto)}`}>Gestionar</Link></div>)}</div> : <p className="empty-state">{empty}</p>
  return <section className="dashboard-content"><div className="page-heading page-heading--inline"><div><p className="eyebrow">Seguimiento</p><h1>Alertas</h1><p>Prioriza las acciones vencidas y los seguimientos de los próximos siete días.</p></div><button className="secondary-button" onClick={load} type="button">Actualizar</button></div>{error && <p className="notice" role="alert">{error}</p>}{loading ? <p className="empty-state">Cargando alertas…</p> : <><section><h2 className="alert-heading">Vencidas ({overdue.length})</h2>{renderItems(overdue, 'No hay seguimientos vencidos.')}</section><section><h2 className="alert-heading">Próximas ({upcoming.length})</h2>{renderItems(upcoming, 'No hay seguimientos en los próximos siete días.')}</section></>}</section>
}
