import { useEffect, useState } from 'react'
import { ApiError } from '../../core/http/api-client'
import { Pagination } from '../../shared/components/Pagination'
import { getAuditEvents } from './audit.api'
import './audit.css'

const dateFormat = new Intl.DateTimeFormat('es-BO', { dateStyle: 'medium', timeStyle: 'short' })
const entities = ['contactos', 'oportunidades', 'usuarios', 'campanas', 'postulaciones', 'matriculas', 'cuotas', 'pagos_cuota', 'eventos']

export default function AuditPage() {
  const [filters, setFilters] = useState({ tabla: '', registroId: '' })
  const [page, setPage] = useState(1)
  const [result, setResult] = useState({ data: [], meta: { total: 0, pageSize: 25 } })
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState('')
  const [expanded, setExpanded] = useState(null)
  const load = () => {
    setLoading(true); setError('')
    getAuditEvents({ ...filters, page, pageSize: 25 }).then((next) => setResult({ data: next.data ?? [], meta: next.meta ?? { total: 0, pageSize: 25 } })).catch((cause) => setError(cause instanceof ApiError ? cause.message : 'No fue posible cargar la trazabilidad.')).finally(() => setLoading(false))
  }
  // eslint-disable-next-line react-hooks/exhaustive-deps
  useEffect(() => { const timer = setTimeout(load, 0); return () => clearTimeout(timer) }, [filters, page])
  const updateFilter = (key) => (event) => { setPage(1); setFilters((current) => ({ ...current, [key]: event.target.value })) }
  return <section className="dashboard-content">
    <div className="page-heading page-heading--inline"><div><p className="eyebrow">Administración</p><h1>Trazabilidad</h1><p>Consulta las gestiones y cambios registrados por cada usuario.</p></div><button className="secondary-button" type="button" onClick={load}>Actualizar</button></div>
    <div className="opportunity-filters"><select aria-label="Entidad" onChange={updateFilter('tabla')} value={filters.tabla}><option value="">Todas las entidades</option>{entities.map((entity) => <option key={entity} value={entity}>{entity.replace('_', ' ')}</option>)}</select><input aria-label="ID de registro" min="1" onChange={updateFilter('registroId')} placeholder="ID de registro" type="number" value={filters.registroId} /><button className="table-action" onClick={() => { setFilters({ tabla: '', registroId: '' }); setPage(1) }} type="button">Limpiar filtros</button></div>
    {error && <p className="notice" role="alert">{error}</p>}
    <article className="panel-card audit-list">{loading ? <p className="empty-state">Cargando trazabilidad…</p> : result.data.length ? result.data.map((event) => <article className="audit-event" key={event.id}><button className="audit-event__summary" onClick={() => setExpanded((current) => current === event.id ? null : event.id)} type="button"><div><strong>{event.accion} · {event.tabla}</strong><small>Registro #{event.registroId} · {event.usuario ?? 'Sistema'} · {dateFormat.format(new Date(event.fechaEvento))}</small></div><span>{expanded === event.id ? 'Ocultar detalle' : 'Ver detalle'}</span></button>{expanded === event.id && <div className="audit-event__detail"><div><h3>Antes</h3><pre>{JSON.stringify(event.datosAnteriores ?? {}, null, 2)}</pre></div><div><h3>Después</h3><pre>{JSON.stringify(event.datosNuevos ?? {}, null, 2)}</pre></div></div>}</article>) : <p className="empty-state">No se encontraron eventos para los filtros seleccionados.</p>}</article>
    <Pagination itemLabel="eventos" onPageChange={setPage} page={page} pageSize={result.meta.pageSize ?? 25} total={result.meta.total ?? 0} />
  </section>
}
