import { useEffect, useState } from 'react'
import { useSearchParams } from 'react-router-dom'
import { getSession } from '../../core/auth/session'
import { ApiError } from '../../core/http/api-client'
import { downloadExcelWorkbook } from '../../shared/export/spreadsheet-xml'
import { AppIcon } from '../../shared/icons/AppIcon'
import { Pagination } from '../../shared/components/Pagination'
import { getCampaigns, getSources } from '../marketing/marketing.api'
import { getPrograms } from '../programs/programs.api'
import { assignOpportunities, changeOpportunityStage, closeOpportunity, createApplication, getAdvisorLoad, getOpportunities, getOpportunityDetail, getOpportunityTasks, registerConsultation, registerInteraction, reopenOpportunity, scheduleOpportunityTask } from './opportunities.api'
import './opportunities.css'
import './opportunities-layout.css'
import './opportunities-actions.css'
import './opportunities-actions-layout.css'
import './opportunities-detail-view.css'
import './opportunities-detail-ux.css'
import './opportunities-detail-tabs.css'
import './opportunities-detail-view-only.css'
import './opportunities-detail-header.css'

const nativeDateFormat = new Intl.DateTimeFormat('es-BO', { dateStyle: 'medium' })
const dateFormat = {
  format(value) {
    const date = value instanceof Date ? value : new Date(value)
    return Number.isNaN(date.getTime()) ? 'Sin fecha' : nativeDateFormat.format(date)
  },
}
const emptyFilters = { desde: '', hasta: '', programaId: '', fuenteId: '', campanaId: '', etapa: '', cierre: '', responsableId: '' }
const referenceCache = new Map()

function getCachedReference(key, loader) {
  const cached = referenceCache.get(key)
  if (cached && Date.now() - cached.createdAt < 5 * 60 * 1000) return cached.request
  const request = loader().catch((cause) => { referenceCache.delete(key); throw cause })
  referenceCache.set(key, { createdAt: Date.now(), request })
  return request
}

function FunnelWorkspace({ detail, editions, saving, onStage, onClose, onReopen, onApplication }) {
  const [panel, setPanel] = useState('etapa')
  const tabs = [
    ['etapa', 'Etapa'],
    ['postulacion', 'Postulación'],
    ['cierre', detail.estaAbierta ? 'Cierre' : 'Reabrir'],
  ]
  return <section className="funnel-workspace" aria-label="Gestión del embudo">
    <nav className="funnel-workspace__tabs" aria-label="Acciones del embudo" role="tablist">
      {tabs.map(([id, label]) => <button aria-selected={panel === id} className={panel === id ? 'active' : ''} key={id} onClick={() => setPanel(id)} role="tab" type="button">{label}</button>)}
    </nav>
    {panel === 'etapa' && <form className="funnel-workspace__form" onSubmit={onStage}>
      <label>Etapa de la oportunidad<select defaultValue={detail.etapa.clave} name="etapa" disabled={!detail.estaAbierta} required><option value="NUEVO">Nuevo</option><option value="CONTACTADO">Contactado</option><option value="INFORMACION_ENVIADA">Información enviada</option><option value="EN_SEGUIMIENTO">En seguimiento</option><option value="INTERESADO_INSCRIBIRSE">Interesado en inscribirse</option><option value="DOCUMENTACION_PENDIENTE">Documentación pendiente</option><option value="PAGO_PENDIENTE">Pago pendiente</option></select></label><button className="primary-button" disabled={saving || !detail.estaAbierta} type="submit">Actualizar etapa</button>
    </form>}
    {panel === 'postulacion' && <form className="funnel-workspace__form" onSubmit={onApplication}>
      <label>Edición activa<select defaultValue="" name="edicionId" disabled={!detail.estaAbierta || !editions.some((edition) => edition.activo)} required><option disabled value="">Seleccione una edición</option>{editions.filter((edition) => edition.activo).map((edition) => <option key={edition.id} value={edition.id}>{edition.codigo}{edition.fechaInicio ? ` · Inicio ${dateFormat.format(new Date(edition.fechaInicio))}` : ''}</option>)}</select></label><button className="primary-button" disabled={saving || !detail.estaAbierta || !editions.some((edition) => edition.activo)} type="submit">Crear postulación</button>{!editions.some((edition) => edition.activo) && <small>No hay ediciones activas para este programa.</small>}
    </form>}
    {panel === 'cierre' && (detail.estaAbierta ? <form className="funnel-workspace__form funnel-workspace__form--danger" onSubmit={onClose}>
      <label>Motivo de cierre<select defaultValue="" name="cierre" required><option disabled value="">Seleccione un cierre</option><option value="NO_INTERESADO">No interesado</option><option value="NO_RESPONDE">No responde</option><option value="POSTERGO">Postergó</option><option value="PERDIDO">Perdido</option></select></label><label>Motivo específico<select defaultValue="" name="motivoPerdida" required><option disabled value="">Seleccione un motivo</option><option value="PRECIO">Precio</option><option value="HORARIO">Horario</option><option value="MODALIDAD">Modalidad</option><option value="NO_RESPONDIO">No respondió</option><option value="ELIGIO_OTRA_INSTITUCION">Otra institución</option><option value="POSTERGO_ESTUDIOS">Postergó estudios</option><option value="NO_CUMPLE_REQUISITOS">No cumple requisitos</option><option value="OTRO">Otro</option></select></label><label className="funnel-workspace__wide">Detalle<input name="detalle" placeholder="Detalle opcional" /></label><button className="table-action table-action--danger" disabled={saving} type="submit">Cerrar oportunidad</button>
    </form> : <div className="funnel-workspace__closed"><p>Esta oportunidad está cerrada como <strong>{detail.cierre}</strong>.</p><button className="secondary-button" disabled={saving} onClick={onReopen} type="button">Reabrir oportunidad</button></div>)}
  </section>
}

export default function OpportunitiesPage() {
  const [searchParams] = useSearchParams()
  const [result, setResult] = useState({ data: [], meta: { total: 0 } })
  const [advisors, setAdvisors] = useState([]); const [programs, setPrograms] = useState([]); const [sources, setSources] = useState([]); const [campaigns, setCampaigns] = useState([])
  const [selected, setSelected] = useState([]); const [advisorId, setAdvisorId] = useState(''); const [query, setQuery] = useState(''); const [appliedQuery, setAppliedQuery] = useState(''); const [filters, setFilters] = useState(emptyFilters); const [page, setPage] = useState(1)
  const [loading, setLoading] = useState(true); const [assigning, setAssigning] = useState(false); const [detail, setDetail] = useState(null); const [detailMode, setDetailMode] = useState('view'); const [detailTab, setDetailTab] = useState('resumen'); const [interactions, setInteractions] = useState([]); const [opportunityTasks, setOpportunityTasks] = useState([]); const [opportunityHistory, setOpportunityHistory] = useState([]); const [editions, setEditions] = useState([]); const [detailLoading, setDetailLoading] = useState(false); const [savingActivity, setSavingActivity] = useState(false); const [showCreate, setShowCreate] = useState(false); const [showFilters, setShowFilters] = useState(false); const [creating, setCreating] = useState(false); const [error, setError] = useState('')
  const canAssign = ['ADMIN', 'DIRECTOR'].includes(getSession()?.usuario?.rol)
  const showingDetail = Boolean(detail || detailLoading)
  const closeDetail = () => { setDetail(null); setDetailMode('view'); setDetailTab('resumen'); setInteractions([]); setOpportunityTasks([]); setOpportunityHistory([]); setEditions([]) }

  const load = () => {
    setLoading(true); setError('')
    const jobs = [
      getOpportunities({ q: appliedQuery, ...filters, page }),
      getCachedReference('programs', getPrograms),
      getCachedReference('sources', getSources),
      getCachedReference('campaigns', getCampaigns),
    ]
    if (canAssign) jobs.push(getAdvisorLoad())
    Promise.all(jobs).then(([next, programData, sourceData, campaignData, loadData]) => {
      setResult({ data: next.data ?? [], meta: next.meta ?? { total: 0 } }); setPrograms(programData ?? []); setSources(sourceData ?? []); setCampaigns(campaignData ?? []); setAdvisors(loadData ?? []); setSelected([])
    }).catch((cause) => setError(cause instanceof ApiError ? cause.message : 'No fue posible cargar las oportunidades.')).finally(() => setLoading(false))
  }
  // eslint-disable-next-line react-hooks/exhaustive-deps
  useEffect(() => { const timer = setTimeout(load, 0); return () => clearTimeout(timer) }, [appliedQuery, filters, page])
  useEffect(() => { const quickSearch = searchParams.get('busqueda') ?? ''; const timer = setTimeout(() => { setPage(1); setQuery(quickSearch); setAppliedQuery(quickSearch) }, 0); return () => clearTimeout(timer) }, [searchParams])
  useEffect(() => {
    if (query === appliedQuery) return undefined
    const timer = window.setTimeout(() => { setPage(1); setAppliedQuery(query) }, 350)
    return () => window.clearTimeout(timer)
  }, [query, appliedQuery])
  useEffect(() => {
    if (!error) return undefined
    const timer = window.setTimeout(() => setError(''), 10_000)
    return () => window.clearTimeout(timer)
  }, [error])

  const search = (event) => { event.preventDefault(); setPage(1); setAppliedQuery(query) }
  const syncVisibleOpportunity = (opportunity) => {
    if (!opportunity) return
    setResult((current) => ({ ...current, data: current.data.map((item) => item.id === opportunity.id ? {
      ...item, etapa: opportunity.etapa, cierre: opportunity.cierre, estaAbierta: opportunity.estaAbierta,
    } : item) }))
  }
  const setFilter = (key) => (event) => { setPage(1); setFilters((current) => ({ ...current, [key]: event.target.value })) }
  const toggle = (id) => setSelected((ids) => ids.includes(id) ? ids.filter((item) => item !== id) : [...ids, id])
  const toggleCurrentPage = () => {
    const visibleIds = result.data.map((item) => item.id)
    const allSelected = visibleIds.length > 0 && visibleIds.every((id) => selected.includes(id))
    setSelected((ids) => allSelected ? ids.filter((id) => !visibleIds.includes(id)) : [...new Set([...ids, ...visibleIds])])
  }
  const assign = async () => { if (!selected.length) return; setAssigning(true); setError(''); try { await assignOpportunities(selected, advisorId ? Number(advisorId) : null); load() } catch (cause) { setError(cause instanceof ApiError ? cause.message : 'No fue posible reasignar las oportunidades.') } finally { setAssigning(false) } }
  const openDetail = async (id, mode = 'view') => {
    setDetailMode(mode); setDetailTab(mode === 'edit' ? 'registrar' : 'resumen'); setDetailLoading(true); setError('')
    try {
      const nextDetail = await getOpportunityDetail(id)
      const opportunity = nextDetail.opportunity
      setDetail(opportunity)
      setDetailLoading(false)
      setInteractions(nextDetail.interactions ?? []); setOpportunityTasks(nextDetail.tasks ?? []); setOpportunityHistory(nextDetail.history ?? []); setEditions(nextDetail.editions ?? [])
      return nextDetail
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : 'No fue posible cargar el detalle de la oportunidad.')
    } finally { setDetailLoading(false) }
  }
  const handleDetailTabKeyDown = (event) => { const tabs = ['registrar', 'historial', 'seguimiento', 'embudo']; const current = tabs.indexOf(detailTab); let next = current; if (event.key === 'ArrowRight') next = (current + 1) % tabs.length; else if (event.key === 'ArrowLeft') next = (current - 1 + tabs.length) % tabs.length; else if (event.key === 'Home') next = 0; else if (event.key === 'End') next = tabs.length - 1; else return; event.preventDefault(); const tab = tabs[next]; setDetailTab(tab); requestAnimationFrame(() => document.querySelector(`[data-detail-tab="${tab}"]`)?.focus()) }
  const saveInteraction = async (event) => {
    event.preventDefault()
    if (!detail) return
    const formElement = event.currentTarget
    const form = new FormData(formElement)
    setSavingActivity(true)
    setError('')
    try {
      await registerInteraction(detail.id, {
        tipoActividad: form.get('tipoActividad'),
        direccion: form.get('direccion'),
        observaciones: form.get('observaciones'),
        fechaInteraccion: new Date().toISOString(),
        nuevaEtapa: form.get('nuevaEtapa') || undefined,
      })
      formElement.reset()
      const refreshed = await openDetail(detail.id, 'edit')
      syncVisibleOpportunity(refreshed?.opportunity)
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : 'No fue posible guardar la gestión.')
    } finally {
      setSavingActivity(false)
    }
  }
  const saveTask = async (event) => {
    event.preventDefault()
    if (!detail) return
    const formElement = event.currentTarget
    const form = new FormData(formElement)
    setSavingActivity(true)
    setError('')
    try {
      await scheduleOpportunityTask(detail.id, {
        descripcion: form.get('descripcion'),
        tipoActividad: form.get('tipoActividad'),
        fechaProgramada: new Date(form.get('fechaProgramada')).toISOString(),
      })
      const refreshedTasks = await getOpportunityTasks(detail.id).catch(() => null)
      if (refreshedTasks) setOpportunityTasks(refreshedTasks)
      formElement.reset()
      setError('Seguimiento programado correctamente.')
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : 'No fue posible programar el seguimiento.')
    } finally {
      setSavingActivity(false)
    }
  }
  const updateStage = async (event) => {
    event.preventDefault()
    if (!detail) return
    const etapa = new FormData(event.currentTarget).get('etapa')
    setSavingActivity(true)
    setError('')
    try {
      await changeOpportunityStage(detail.id, etapa)
      const refreshed = await openDetail(detail.id, 'edit')
      syncVisibleOpportunity(refreshed?.opportunity)
      setDetailTab('embudo')
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : 'No fue posible cambiar la etapa.')
    } finally {
      setSavingActivity(false)
    }
  }
  const closeCurrentOpportunity = async (event) => { event.preventDefault(); if (!detail) return; const form = new FormData(event.currentTarget); setSavingActivity(true); setError(''); try { await closeOpportunity(detail.id, { cierre: form.get('cierre'), motivoPerdida: form.get('motivoPerdida'), detalle: form.get('detalle') || undefined }); const refreshed = await openDetail(detail.id); syncVisibleOpportunity(refreshed?.opportunity) } catch (cause) { setError(cause instanceof ApiError ? cause.message : 'No fue posible cerrar la oportunidad.') } finally { setSavingActivity(false) } }
  const reopenCurrentOpportunity = async () => { if (!detail || !window.confirm('¿Reabrir esta oportunidad?')) return; setSavingActivity(true); setError(''); try { await reopenOpportunity(detail.id); const refreshed = await openDetail(detail.id); syncVisibleOpportunity(refreshed?.opportunity) } catch (cause) { setError(cause instanceof ApiError ? cause.message : 'No fue posible reabrir la oportunidad.') } finally { setSavingActivity(false) } }
  const createCurrentApplication = async (event) => { event.preventDefault(); if (!detail) return; const formElement = event.currentTarget; const edicionId = Number(new FormData(formElement).get('edicionId')); if (!edicionId) return; setSavingActivity(true); setError(''); try { await createApplication(detail.id, edicionId); setError('Postulación registrada correctamente.'); formElement.reset() } catch (cause) { setError(cause instanceof ApiError ? cause.message : 'No fue posible registrar la postulación.') } finally { setSavingActivity(false) } }
  const createConsultation = async (event) => {
    event.preventDefault()
    const formElement = event.currentTarget
    const form = new FormData(formElement)
    const celular = String(form.get('celular') ?? '').trim()
    const correo = String(form.get('correo') ?? '').trim()
    if (!celular && !correo) {
      setError('Ingrese al menos un celular o correo electrónico para registrar la consulta.')
      return
    }
    setCreating(true)
    setError('')
    try {
      const result = await registerConsultation({
        contacto: {
          nombres: form.get('nombres'),
          apellidos: form.get('apellidos'),
          celular: celular || null,
          correo: correo || null,
          ciudad: form.get('ciudad') || null,
        },
        oportunidad: {
          programaId: Number(form.get('programaId')),
          fuenteId: Number(form.get('fuenteId')),
          campanaId: form.get('campanaId') ? Number(form.get('campanaId')) : null,
          modalidadInteres: form.get('modalidadInteres') || null,
          consultaInicial: form.get('consultaInicial') || null,
          prioridad: form.get('prioridad'),
        },
      })
      formElement.reset()
      setShowCreate(false)
      setError(result.contactoReutilizado ? 'Consulta registrada: se reutilizó el contacto existente.' : 'Consulta registrada correctamente.')
      load()
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : 'No fue posible registrar la consulta.')
    } finally {
      setCreating(false)
    }
  }
  const exportExcel = async () => {
    setError('')
    try {
      const rows = []; let page = 1; let total = 0
      do { const response = await getOpportunities({ q: appliedQuery, ...filters, page, pageSize: 100 }); rows.push(...(response.data ?? [])); total = response.meta?.total ?? rows.length; page += 1 } while (rows.length < total && page <= Math.ceil(total / 100))
      downloadExcelWorkbook(`oportunidades-${new Date().toISOString().slice(0, 10)}.xlsx`, [{ name: 'Oportunidades', rows: rows.map((item) => ({ Contacto: item.nombreCompleto, Celular: item.celular ?? '', Correo: item.correo ?? '', Programa: item.programa, Fuente: item.fuente ?? '', Etapa: item.etapa.descripcion, Estado: item.cierre, 'Fecha de creación': new Date(item.fechaCreacion).toLocaleDateString('es-BO') })) }])
    } catch (cause) { setError(cause instanceof ApiError ? cause.message : 'No fue posible exportar las oportunidades.') }
  }

  return <section className={`dashboard-content opportunities-page ${showCreate ? 'opportunities-page--creating' : ''} ${showingDetail ? `opportunities-page--detail-view opportunities-page--detail-mode-${detailMode} opportunities-page--detail-tab-${detailTab}` : ''}`}>
    {showCreate && <button className="consultation-back" aria-label="Volver a oportunidades" title="Volver a oportunidades" onClick={() => setShowCreate(false)} type="button"><AppIcon name="arrow-down-01" size={20} /></button>}
    {showingDetail && <button className="detail-back" aria-label="Volver a la tabla de oportunidades" title="Volver a oportunidades" onClick={closeDetail} type="button"><AppIcon name="arrow-left-01" size={20} /></button>}
    {showingDetail && detail && detailMode === 'edit' && <nav aria-label="Opciones de gestión" className="opportunity-detail-tabs" role="tablist"><button aria-controls="opportunity-management-panel" aria-selected={detailTab === 'registrar'} className={detailTab === 'registrar' ? 'active' : ''} data-detail-tab="registrar" onClick={() => setDetailTab('registrar')} onKeyDown={handleDetailTabKeyDown} role="tab" tabIndex={detailTab === 'registrar' ? 0 : -1} type="button">Registrar</button><button aria-controls="opportunity-management-panel" aria-selected={detailTab === 'historial'} className={detailTab === 'historial' ? 'active' : ''} data-detail-tab="historial" onClick={() => setDetailTab('historial')} onKeyDown={handleDetailTabKeyDown} role="tab" tabIndex={detailTab === 'historial' ? 0 : -1} type="button">Historial</button><button aria-controls="opportunity-management-panel" aria-selected={detailTab === 'seguimiento'} className={detailTab === 'seguimiento' ? 'active' : ''} data-detail-tab="seguimiento" onClick={() => setDetailTab('seguimiento')} onKeyDown={handleDetailTabKeyDown} role="tab" tabIndex={detailTab === 'seguimiento' ? 0 : -1} type="button">Programar seguimiento</button><button aria-controls="opportunity-management-panel" aria-selected={detailTab === 'embudo'} className={detailTab === 'embudo' ? 'active' : ''} data-detail-tab="embudo" onClick={() => setDetailTab('embudo')} onKeyDown={handleDetailTabKeyDown} role="tab" tabIndex={detailTab === 'embudo' ? 0 : -1} type="button">Embudo</button></nav>}
    {detail && detailMode === 'edit' && detailTab === 'embudo' && <FunnelWorkspace detail={detail} editions={editions} saving={savingActivity} onStage={updateStage} onClose={closeCurrentOpportunity} onReopen={reopenCurrentOpportunity} onApplication={createCurrentApplication} />}
    {showCreate && <form className="panel-card contact-editor consultation-form" onSubmit={createConsultation}><div><p className="eyebrow">Captación</p><h2>Registrar nueva consulta</h2></div><label>Nombres<input name="nombres" required /></label><label>Apellidos<input name="apellidos" required /></label><label>Celular<input name="celular" placeholder="Ej.: 71234567" /></label><label>Correo electrónico<input name="correo" type="email" /></label><label>Ciudad<input name="ciudad" /></label><label>Programa<select name="programaId" required defaultValue=""><option disabled value="">Seleccione un programa</option>{programs.filter((program) => program.activo).map((program) => <option key={program.id} value={program.id}>{program.nombre}</option>)}</select></label><label>Fuente<select name="fuenteId" required defaultValue=""><option disabled value="">Seleccione una fuente</option>{sources.filter((source) => source.activo).map((source) => <option key={source.id} value={source.id}>{source.nombre}</option>)}</select></label><label>Campaña<select name="campanaId" defaultValue=""><option value="">Sin campaña</option>{campaigns.filter((campaign) => campaign.activo).map((campaign) => <option key={campaign.id} value={campaign.id}>{campaign.nombre}</option>)}</select></label><label>Modalidad<select name="modalidadInteres" defaultValue=""><option value="">Sin preferencia</option><option value="PRESENCIAL">Presencial</option><option value="VIRTUAL">Virtual</option><option value="HIBRIDA">Híbrida</option></select></label><label>Prioridad<select name="prioridad" defaultValue="MEDIA"><option value="ALTA">Alta</option><option value="MEDIA">Media</option><option value="BAJA">Baja</option></select></label><label className="consultation-form__wide">Consulta inicial<textarea name="consultaInicial" placeholder="Interés, programa consultado, condiciones u observaciones…" /></label><div className="contact-editor__actions"><button className="secondary-button" onClick={() => setShowCreate(false)} type="button">Cancelar</button><button className="primary-button" disabled={creating} type="submit">{creating ? 'Registrando…' : 'Registrar consulta'}</button></div></form>}
    <div className="opportunity-toolbar"><form className="search-bar" onSubmit={search}><input aria-label="Buscar oportunidades" placeholder="Buscar por nombre, celular, correo o programa" value={query} onChange={(event) => setQuery(event.target.value)} /><button className="primary-button" aria-label="Buscar" title="Buscar" type="submit"><AppIcon name="search-normal" size={18} /></button></form><div className="opportunity-toolbar__actions"><button className={`icon-action ${showFilters ? 'icon-action--active' : ''}`} aria-expanded={showFilters} aria-label="Mostrar filtros" title="Filtros" onClick={() => setShowFilters((value) => !value)} type="button"><AppIcon name="filter" size={18} /></button><button className="icon-action" aria-label="Exportar a Excel" title="Exportar a Excel" onClick={exportExcel} type="button"><AppIcon name="document-text" size={18} /></button><button className="icon-action icon-action--primary" aria-label={showCreate ? 'Cancelar nueva consulta' : 'Nueva consulta'} title={showCreate ? 'Cancelar nueva consulta' : 'Nueva consulta'} onClick={() => { setSelected([]); setShowCreate((value) => !value) }} type="button"><AppIcon name={showCreate ? 'minus-circle' : 'add-circle'} size={19} /></button>{canAssign && <button className="icon-action" aria-label="Actualizar oportunidades" title="Actualizar oportunidades" onClick={load} type="button"><AppIcon name="setting" size={18} /></button>}</div></div>
    {showFilters && <div className="opportunity-filters">
      <input aria-label="Desde" onChange={setFilter('desde')} type="date" value={filters.desde} /><input aria-label="Hasta" onChange={setFilter('hasta')} type="date" value={filters.hasta} />
      <select aria-label="Programa" onChange={setFilter('programaId')} value={filters.programaId}><option value="">Todos los programas</option>{programs.filter((program) => program.activo).map((program, index) => <option key={`programa-${program.id ?? program.codigo ?? index}`} value={program.id}>{program.nombre}</option>)}</select>
      <select aria-label="Fuente" onChange={setFilter('fuenteId')} value={filters.fuenteId}><option value="">Todas las fuentes</option>{sources.filter((source) => source.activo).map((source, index) => <option key={`fuente-${source.id ?? source.nombre ?? index}`} value={source.id}>{source.nombre}</option>)}</select>
      <select aria-label="Campaña" onChange={setFilter('campanaId')} value={filters.campanaId}><option value="">Todas las campañas</option>{campaigns.filter((campaign) => campaign.activo).map((campaign, index) => <option key={`campana-${campaign.id ?? campaign.nombre ?? index}`} value={campaign.id}>{campaign.nombre}</option>)}</select>
      {canAssign && <select aria-label="Responsable" onChange={setFilter('responsableId')} value={filters.responsableId}><option value="">Todos los responsables</option>{advisors.map((advisor, index) => <option key={`asesor-${advisor.id ?? advisor.correo ?? index}`} value={advisor.id}>{advisor.nombreCompleto}</option>)}</select>}
      <select aria-label="Etapa" onChange={setFilter('etapa')} value={filters.etapa}><option value="">Todas las etapas</option><option value="NUEVO">Nuevo</option><option value="CONTACTADO">Contactado</option><option value="INFORMACION_ENVIADA">Información enviada</option><option value="EN_SEGUIMIENTO">En seguimiento</option><option value="INTERESADO_INSCRIBIRSE">Interesado</option><option value="DOCUMENTACION_PENDIENTE">Documentación pendiente</option><option value="PAGO_PENDIENTE">Pago pendiente</option><option value="MATRICULADO">Matriculado</option></select>
      <select aria-label="Cierre" onChange={setFilter('cierre')} value={filters.cierre}><option value="">Todos los estados</option><option value="ACTIVO">Activo</option><option value="NO_INTERESADO">No interesado</option><option value="NO_RESPONDE">No responde</option><option value="POSTERGO">Postergó</option><option value="PERDIDO">Perdido</option><option value="GANADO">Ganado</option></select><button className="filter-clear-button" aria-label="Limpiar filtros" title="Limpiar filtros" onClick={() => { setPage(1); setFilters(emptyFilters) }} type="button"><AppIcon name="close-circle" size={17} /></button>
    </div>}
    {canAssign && selected.length > 0 && <div className="bulk-assignment" role="region" aria-label="Asignación múltiple"><strong>{selected.length} seleccionada{selected.length === 1 ? '' : 's'}</strong><select aria-label="Asignar seleccionadas a" value={advisorId} onChange={(event) => setAdvisorId(event.target.value)}><option value="">Sin responsable</option>{advisors.map((advisor) => <option key={advisor.id} value={advisor.id}>{advisor.nombreCompleto} · {advisor.oportunidadesAbiertas} abiertas</option>)}</select><button className="table-action bulk-assignment__submit" disabled={assigning} onClick={assign} type="button">{assigning ? 'Asignando…' : 'Asignar'}</button><button aria-label="Cancelar selección" className="bulk-assignment__clear" onClick={() => setSelected([])} title="Cancelar selección" type="button"><AppIcon name="close-circle" size={17} /></button></div>}
    {error && <p className="notice" role="alert">{error}</p>}
    <article className="panel-card opportunity-table">{loading ? <p className="empty-state">Cargando oportunidades…</p> : result.data.length ? <><div className={`opportunity-row opportunity-row--heading ${canAssign ? 'opportunity-row--selectable' : ''}`}>{canAssign && <span><input aria-label="Seleccionar todas las oportunidades de esta página" checked={result.data.length > 0 && result.data.every((item) => selected.includes(item.id))} onChange={toggleCurrentPage} type="checkbox" /></span>}<span>Contacto</span><span>Programa</span><span>Etapa</span><span>Fecha</span><span>Acciones</span></div>{result.data.map((item) => <div className={`opportunity-row ${canAssign ? 'opportunity-row--selectable' : ''}`} key={item.id}>{canAssign && <input aria-label={`Seleccionar ${item.nombreCompleto}`} checked={selected.includes(item.id)} onChange={() => toggle(item.id)} type="checkbox" />}<button className="opportunity-open" onClick={() => openDetail(item.id)} type="button"><strong>{item.nombreCompleto}</strong></button><span>{item.programa}</span><span className="status-pill" style={{ '--stage-color': item.etapa.color ?? '#1463a5' }}>{item.etapa.descripcion}</span><span>{dateFormat.format(new Date(item.fechaCreacion))}</span><span className="row-actions"><button aria-label={`Ver ${item.nombreCompleto}`} className="row-icon-action" onClick={() => openDetail(item.id)} title="Ver ficha" type="button"><AppIcon name="eye" size={17} /></button><button aria-label={`Editar ${item.nombreCompleto}`} className="row-icon-action" onClick={() => openDetail(item.id, 'edit')} title="Editar oportunidad" type="button"><AppIcon name="edit" size={16} /></button></span></div>)}</> : <p className="empty-state">No encontramos oportunidades con esos criterios.</p>}</article><Pagination itemLabel="oportunidades" onPageChange={setPage} page={page} pageSize={(result.meta.pageSize ?? result.data.length) || 1} total={result.meta.total ?? 0} />
    {(detail || detailLoading) && <section aria-labelledby="opportunity-management-title" className="panel-card opportunity-detail" id="opportunity-management-panel" role={detailMode === 'edit' ? 'tabpanel' : undefined}>{detailLoading ? <p className="empty-state">Cargando ficha…</p> : <><div className="opportunity-detail__header"><div><p className="eyebrow">Ficha de gestión</p><h2 id="opportunity-management-title">{detail.nombreCompleto}</h2><p className="opportunity-detail__meta">{[detail.programa, detail.fuente, detail.etapa.descripcion].filter(Boolean).join(' — ')}</p></div></div><div className="opportunity-detail__grid"><div><h3>Registrar observación o actividad</h3><form className="interaction-form" onSubmit={saveInteraction}><div className="interaction-form__row"><select defaultValue="LLAMADA" name="tipoActividad"><option value="LLAMADA">Llamada</option><option value="WHATSAPP">WhatsApp</option><option value="CORREO">Correo</option><option value="REUNION">Reunión</option><option value="NOTA_INTERNA">Nota interna</option></select><select defaultValue="SALIENTE" name="direccion"><option value="SALIENTE">Saliente</option><option value="ENTRANTE">Entrante</option><option value="INTERNA">Interna</option></select></div><textarea name="observaciones" placeholder="Escribe la gestión realizada y los acuerdos…" required /><select defaultValue="" name="nuevaEtapa"><option value="">Mantener etapa actual</option><option value="CONTACTADO">Contactado</option><option value="INFORMACION_ENVIADA">Información enviada</option><option value="EN_SEGUIMIENTO">En seguimiento</option><option value="INTERESADO_INSCRIBIRSE">Interesado en inscribirse</option><option value="DOCUMENTACION_PENDIENTE">Documentación pendiente</option><option value="PAGO_PENDIENTE">Pago pendiente</option></select><button className="primary-button" disabled={savingActivity || !detail.estaAbierta} type="submit">Guardar gestión</button></form><h3 style={{ marginTop: '1.25rem' }}>Programar seguimiento</h3><form className="follow-up-form" onSubmit={saveTask}><input name="descripcion" placeholder="Ej.: llamar para confirmar documentación" required /><div className="interaction-form__row"><input name="fechaProgramada" required type="datetime-local" /><select defaultValue="LLAMADA" name="tipoActividad"><option value="LLAMADA">Llamada</option><option value="WHATSAPP">WhatsApp</option><option value="CORREO">Correo</option><option value="REUNION">Reunión</option><option value="NOTA_INTERNA">Nota interna</option></select></div><button className="secondary-button" disabled={savingActivity || !detail.estaAbierta} type="submit">Programar seguimiento</button></form></div><div><h3>Historial de gestiones</h3>{interactions.length ? <ol className="activity-list">{interactions.map((activity) => <li key={activity.id}><strong>{activity.tipoActividad.replace('_', ' ')}</strong><p>{activity.observaciones}</p><small>{activity.usuario} · {dateFormat.format(new Date(activity.fechaInteraccion))}</small></li>)}</ol> : <p className="empty-state">Aún no hay gestiones registradas.</p>}</div></div></>}</section>}
    {detail && <section className="opportunity-operational-detail"><article className="panel-card"><h3>Tareas asociadas</h3>{opportunityTasks.length ? <div className="compact-list">{opportunityTasks.map((task) => <div className="compact-list__row" key={task.id}><div><strong>{task.descripcion}</strong><small>{task.responsable?.nombre} · {dateFormat.format(new Date(task.fechaProgramada))}</small></div><span className={task.vencida ? 'due-date due-date--overdue' : 'due-date'}>{task.estado}</span></div>)}</div> : <p className="empty-state">No hay tareas asociadas.</p>}</article><article className="panel-card"><h3>Historial de cambios</h3>{opportunityHistory.length ? <ol className="activity-list">{opportunityHistory.map((event) => <li key={event.id}><strong>{event.tipoEvento.replaceAll('_', ' ')}</strong><p>{event.etapaNueva ? `Etapa: ${event.etapaAnterior ?? 'sin etapa'} → ${event.etapaNueva}` : event.cierreNueva ? `Cierre: ${event.cierreAnterior ?? 'sin estado'} → ${event.cierreNueva}` : event.responsableNuevo ? `Responsable: ${event.responsableAnterior ?? 'sin asignar'} → ${event.responsableNuevo}` : 'Gestión actualizada'}</p><small>{event.usuario ?? 'Sistema'} · {dateFormat.format(new Date(event.fechaEvento))}</small></li>)}</ol> : <p className="empty-state">Aún no hay cambios registrados.</p>}</article></section>}
    {detail && <section className="panel-card opportunity-stage-actions"><h3>Control del embudo</h3>{detail.estaAbierta ? <><form className="interaction-form" onSubmit={updateStage}><select defaultValue="" name="etapa" required><option disabled value="">Cambiar etapa…</option><option value="NUEVO">Nuevo</option><option value="CONTACTADO">Contactado</option><option value="INFORMACION_ENVIADA">Información enviada</option><option value="EN_SEGUIMIENTO">En seguimiento</option><option value="INTERESADO_INSCRIBIRSE">Interesado en inscribirse</option><option value="DOCUMENTACION_PENDIENTE">Documentación pendiente</option><option value="PAGO_PENDIENTE">Pago pendiente</option></select><button className="secondary-button" disabled={savingActivity} type="submit">Actualizar etapa</button></form><form className="interaction-form opportunity-close-form" onSubmit={closeCurrentOpportunity}><div className="interaction-form__row"><select defaultValue="" name="cierre" required><option disabled value="">Estado de cierre…</option><option value="NO_INTERESADO">No interesado</option><option value="NO_RESPONDE">No responde</option><option value="POSTERGO">Postergó</option><option value="PERDIDO">Perdido</option></select><select defaultValue="" name="motivoPerdida" required><option disabled value="">Motivo…</option><option value="PRECIO">Precio</option><option value="HORARIO">Horario</option><option value="MODALIDAD">Modalidad</option><option value="NO_RESPONDIO">No respondió</option><option value="ELIGIO_OTRA_INSTITUCION">Otra institución</option><option value="POSTERGO_ESTUDIOS">Postergó estudios</option><option value="NO_CUMPLE_REQUISITOS">No cumple requisitos</option><option value="OTRO">Otro</option></select></div><input name="detalle" placeholder="Detalle de cierre (opcional)" /><button className="table-action table-action--danger" disabled={savingActivity} type="submit">Cerrar oportunidad</button></form></> : canAssign && <button className="secondary-button" disabled={savingActivity} onClick={reopenCurrentOpportunity} type="button">Reabrir oportunidad</button>}</section>}
    {detail?.estaAbierta && <section className="panel-card application-create-card"><h3>Iniciar postulación</h3><p>Selecciona una edición activa para enviar esta oportunidad al proceso de admisión.</p><form className="interaction-form application-create-form" onSubmit={createCurrentApplication}><select defaultValue="" name="edicionId" required><option disabled value="">Seleccione una edición activa</option>{editions.filter((edition) => edition.activo).map((edition, index) => <option key={`edicion-${edition.id ?? edition.codigo ?? index}`} value={edition.id}>{edition.codigo}{edition.fechaInicio ? ` · Inicio ${dateFormat.format(new Date(edition.fechaInicio))}` : ''}</option>)}</select><button className="primary-button" disabled={savingActivity || !editions.some((edition) => edition.activo)} type="submit">Crear postulación</button></form>{!editions.some((edition) => edition.activo) && <small>No hay ediciones activas para este programa.</small>}</section>}
  </section>
}
