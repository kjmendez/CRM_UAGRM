import { useEffect, useState } from 'react'
import { getSession } from '../../core/auth/session'
import { ApiError } from '../../core/http/api-client'
import { Pagination } from '../../shared/components/Pagination'
import { AppIcon } from '../../shared/icons/AppIcon'
import { cancelTask, completeTask, getTasksPage } from '../opportunities/opportunities.api'
import './tasks.css'

const dateFormat = new Intl.DateTimeFormat('es-BO', { dateStyle: 'medium', timeStyle: 'short' })
const statuses = ['PENDIENTE', 'COMPLETADA', 'CANCELADA']

export default function TasksPage() {
  const [result, setResult] = useState({ data: [], meta: { total: 0, pageSize: 12 } })
  const [status, setStatus] = useState('PENDIENTE'); const [scope, setScope] = useState('mine'); const [timeFilter, setTimeFilter] = useState('all'); const [page, setPage] = useState(1); const [error, setError] = useState(''); const [loading, setLoading] = useState(true)
  const canSeeTeam = ['ADMIN', 'DIRECTOR'].includes(getSession()?.usuario?.rol)
  const load = () => { setLoading(true); setError(''); getTasksPage({ estado: status, mias: scope === 'mine' ? 'true' : undefined, vencidas: timeFilter === 'overdue' ? 'true' : undefined, hoy: timeFilter === 'today' ? 'true' : undefined, page, pageSize: 12 }).then((next) => setResult({ data: next.data ?? [], meta: next.meta ?? { total: 0, pageSize: 12 } })).catch((cause) => setError(cause instanceof ApiError ? cause.message : 'No fue posible cargar las tareas.')).finally(() => setLoading(false)) }
  // eslint-disable-next-line react-hooks/exhaustive-deps
  useEffect(() => { const timer = setTimeout(load, 0); return () => clearTimeout(timer) }, [status, scope, timeFilter, page])
  const finish = async (id) => { try { await completeTask(id); load() } catch (cause) { setError(cause instanceof ApiError ? cause.message : 'No fue posible actualizar la tarea.') } }
  const cancel = async (id) => { if (!window.confirm('¿Cancelar esta tarea de seguimiento?')) return; try { await cancelTask(id); load() } catch (cause) { setError(cause instanceof ApiError ? cause.message : 'No fue posible cancelar la tarea.') } }
  const applyStatus = (value) => { setPage(1); setStatus(value); setTimeFilter('all') }
  const setPendingFilter = (value) => { setPage(1); setStatus('PENDIENTE'); setTimeFilter(value) }
  const showActions = status === 'PENDIENTE'

  return <section className="dashboard-content tasks-page">
    <header className="tasks-page__header"><div><p className="eyebrow">Seguimiento</p><h1>Tareas</h1></div><button aria-label="Actualizar tareas" className="icon-action" onClick={load} title="Actualizar" type="button"><AppIcon name="setting" size={18} /></button></header>
    <div className="tasks-toolbar"><div className="tasks-toolbar__statuses">{statuses.map((item) => <button className={status === item ? 'active' : ''} key={item} onClick={() => applyStatus(item)} type="button">{item[0] + item.slice(1).toLowerCase()}</button>)}</div>{status === 'PENDIENTE' && <div className="tasks-toolbar__filters"><button className={timeFilter === 'all' ? 'active' : ''} onClick={() => setPendingFilter('all')} type="button">Todas</button><button className={timeFilter === 'today' ? 'active' : ''} onClick={() => setPendingFilter('today')} type="button">Hoy</button><button className={timeFilter === 'overdue' ? 'active' : ''} onClick={() => setPendingFilter('overdue')} type="button">Vencidas</button>{canSeeTeam && <button className={scope === 'team' ? 'active' : ''} onClick={() => { setPage(1); setScope((value) => value === 'mine' ? 'team' : 'mine') }} type="button">{scope === 'mine' ? 'Equipo' : 'Mis tareas'}</button>}</div>}</div>
    {error && <p className="notice" role="alert">{error}</p>}
    <article className={`panel-card tasks-table ${showActions ? 'tasks-table--with-actions' : 'tasks-table--read-only'}`}>{loading ? <p className="empty-state">Cargando tareas…</p> : result.data.length ? <><div className="tasks-row tasks-row--heading"><span>Tarea</span><span>Responsable</span><span>Programada</span><span>Estado</span>{showActions && <span>Acciones</span>}</div>{result.data.map((task) => <div className="tasks-row" key={task.id}><div className="tasks-row__task"><span className={`task-dot ${task.vencida ? 'task-dot--overdue' : ''}`} /><strong title={task.descripcion}>{task.descripcion}</strong></div><span className="tasks-row__person" title={task.responsable?.nombre ?? 'Sin responsable'}><AppIcon name="people" size={15} />{task.responsable?.nombre ?? 'Sin responsable'}</span><span className="tasks-row__date" title={dateFormat.format(new Date(task.fechaProgramada))}><AppIcon name="task-square" size={15} />{dateFormat.format(new Date(task.fechaProgramada))}</span><span><span className={task.vencida ? 'due-date due-date--overdue' : 'due-date'}>{task.vencida ? 'Vencida' : task.estado[0] + task.estado.slice(1).toLowerCase()}</span></span>{showActions && <span className="task-actions"><button aria-label={`Completar: ${task.descripcion}`} className="task-action-icon task-action-icon--complete" onClick={() => finish(task.id)} title="Completar tarea" type="button"><AppIcon name="task-square" size={17} /></button><button aria-label={`Cancelar: ${task.descripcion}`} className="task-action-icon task-action-icon--cancel" onClick={() => cancel(task.id)} title="Cancelar tarea" type="button"><AppIcon name="close-circle" size={17} /></button></span>}</div>)}</> : <p className="empty-state">No hay tareas para este criterio.</p>}</article>
    <Pagination itemLabel="tareas" onPageChange={setPage} page={page} pageSize={result.meta.pageSize ?? 12} total={result.meta.total ?? 0} />
  </section>
}
