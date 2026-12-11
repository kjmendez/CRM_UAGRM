import { useEffect, useState } from 'react'
import { getSession } from '../../core/auth/session'
import { ApiError } from '../../core/http/api-client'
import { Pagination } from '../../shared/components/Pagination'
import { AppIcon } from '../../shared/icons/AppIcon'
import { createEnrollment } from '../enrollments/enrollments.api'
import { getEditions, getPrograms } from '../programs/programs.api'
import {
  getApplicationDocuments,
  getApplicationByOpportunity,
  getApplications,
  setApplicationDocument,
  updateApplication,
  uploadApplicationDocument,
  verifyApplicationDocument,
} from './applications.api'
import './applications.css'

const dateFormat = new Intl.DateTimeFormat('es-BO', { dateStyle: 'medium' })
const pageSize = 10
const requiredDocuments = ['CI', 'DIPLOMA_ACADEMICO', 'TITULO_PROVISION', 'CURRICULUM', 'FOTOGRAFIA', 'CERTIFICADO_NACIMIENTO', 'CARTA_SOLICITUD']
const documentNames = {
  CI: 'Carnet de identidad',
  DIPLOMA_ACADEMICO: 'Diploma académico',
  TITULO_PROVISION: 'Título provisional',
  CURRICULUM: 'Currículum',
  FOTOGRAFIA: 'Fotografía',
  CERTIFICADO_NACIMIENTO: 'Certificado de nacimiento',
  CARTA_SOLICITUD: 'Carta de solicitud',
}
const statusLabels = {
  EN_REVISION: 'En revisión',
  OBSERVADA: 'Observada',
  ADMITIDA: 'Admitida',
  RECHAZADA: 'Rechazada',
}
const emptyFilters = { estado: '', programaId: '', edicionId: '', desde: '', hasta: '' }

const readableStatus = (status) => statusLabels[status] ?? String(status ?? '').replaceAll('_', ' ')
const formatDate = (value) => {
  const date = value ? new Date(value) : null
  return date && !Number.isNaN(date.getTime()) ? dateFormat.format(date) : 'Sin fecha'
}

const applicationIdOf = (application) => {
  if (!application || typeof application !== 'object') return undefined
  const direct = application.id
    ?? application.postulacionId
    ?? application.postulacion_id
    ?? application.idPostulacion
    ?? application.postulacion?.id
    ?? application.postulacion?.postulacionId
    ?? application.postulacion?.postulacion_id
  if (direct != null) return direct
  const identifier = Object.entries(application).find(([key]) => {
    const normalized = key.replace(/[^a-z0-9]/gi, '').toLowerCase()
    return normalized === 'id' || normalized === 'postulacionid' || normalized === 'idpostulacion'
  })
  return identifier?.[1]
}

const opportunityIdOf = (application) => application?.oportunidadId ?? application?.oportunidad_id ?? application?.opportunityId

export default function ApplicationsPage() {
  const [items, setItems] = useState([])
  const [selected, setSelected] = useState(null)
  const [documents, setDocuments] = useState([])
  const [programs, setPrograms] = useState([])
  const [editions, setEditions] = useState([])
  const [filters, setFilters] = useState(emptyFilters)
  const [filtersVisible, setFiltersVisible] = useState(true)
  const [page, setPage] = useState(1)
  const [error, setError] = useState('')
  const [notice, setNotice] = useState('')
  const [loading, setLoading] = useState(true)
  const [loadingDocuments, setLoadingDocuments] = useState(false)
  const [saving, setSaving] = useState(false)
  const [decision, setDecision] = useState({ estado: 'EN_REVISION', observaciones: '', autorizacionFormal: false })

  const role = getSession()?.usuario?.rol
  const canDecide = ['ADMIN', 'DIRECTOR'].includes(role)
  const canEnroll = role !== 'MARKETING'
  const totalPages = Math.max(1, Math.ceil(items.length / pageSize))
  const currentPage = Math.min(page, totalPages)
  const visibleItems = items.slice((currentPage - 1) * pageSize, currentPage * pageSize)

  const load = (activeFilters = filters) => {
    setLoading(true)
    setError('')
    setPage(1)
    getApplications(activeFilters)
      .then((data) => setItems((data ?? []).map((item) => ({ ...item, id: applicationIdOf(item) }))))
      .catch(() => setError('No fue posible cargar las postulaciones. Revisa los filtros e inténtalo nuevamente.'))
      .finally(() => setLoading(false))
  }

  useEffect(() => { load() }, [])
  useEffect(() => {
    getPrograms().then((data) => setPrograms(data ?? [])).catch(() => setPrograms([]))
  }, [])
  useEffect(() => {
    if (!filters.programaId) {
      setEditions([])
      return
    }
    getEditions(filters.programaId).then((data) => setEditions(data ?? [])).catch(() => setEditions([]))
  }, [filters.programaId])

  const choose = async (application) => {
    let id = Number(applicationIdOf(application))
    if ((!Number.isInteger(id) || id < 1) && opportunityIdOf(application)) {
      try {
        const resolved = await getApplicationByOpportunity(opportunityIdOf(application))
        id = Number(applicationIdOf(resolved))
      } catch (cause) {
        setError(cause instanceof ApiError ? cause.message : 'No fue posible identificar el expediente seleccionado.')
        return
      }
    }
    if (!Number.isInteger(id) || id < 1) {
      setError('No fue posible abrir el expediente porque el registro no tiene un identificador de postulación.')
      return
    }
    const next = { ...application, id }
    setSelected(next)
    setDecision({ estado: next.estado ?? 'EN_REVISION', observaciones: next.observaciones ?? '', autorizacionFormal: false })
    setLoadingDocuments(true)
    setError('')
    setNotice('')
    try {
      setDocuments(await getApplicationDocuments(id))
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : 'No fue posible cargar los documentos.')
    } finally {
      setLoadingDocuments(false)
    }
  }

  const documentFor = (type) => documents.find((item) => item.tipoDocumento === type)
  const updateDocumentState = (type, next) => setDocuments((current) => {
    const exists = current.some((item) => item.tipoDocumento === type)
    return exists
      ? current.map((item) => item.tipoDocumento === type ? { ...item, ...next } : item)
      : [...current, { tipoDocumento: type, ...next }]
  })
  const setReceived = async (type, recibido) => {
    if (!selected) return
    try {
      await setApplicationDocument(selected.id, type, { recibido })
      updateDocumentState(type, { recibido, verificado: recibido ? documentFor(type)?.verificado : false })
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : 'No fue posible actualizar el documento.')
    }
  }
  const verify = async (type, verificado) => {
    if (!selected) return
    try {
      await verifyApplicationDocument(selected.id, type, verificado)
      updateDocumentState(type, { verificado })
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : 'No fue posible verificar el documento.')
    }
  }
  const upload = async (type, file) => {
    if (!selected || !file) return
    setSaving(true)
    setError('')
    try {
      const uploaded = await uploadApplicationDocument(selected.id, type, file)
      updateDocumentState(type, { ...uploaded, recibido: true })
      setNotice(`${documentNames[type]} cargado correctamente.`)
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : 'No fue posible cargar el archivo.')
    } finally {
      setSaving(false)
    }
  }
  const decide = async (event) => {
    event.preventDefault()
    if (!selected) return
    setSaving(true)
    setError('')
    try {
      await updateApplication(selected.id, decision)
      const updated = { ...selected, estado: decision.estado, observaciones: decision.observaciones }
      setSelected(updated)
      setItems((current) => current.map((item) => item.id === selected.id ? updated : item))
      setNotice('La decisión de admisión fue guardada.')
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : 'No fue posible guardar la decisión.')
    } finally {
      setSaving(false)
    }
  }
  const enroll = async (event) => {
    event.preventDefault()
    if (!selected) return
    const form = new FormData(event.currentTarget)
    setSaving(true)
    setError('')
    try {
      await createEnrollment(selected.oportunidadId, { edicionId: selected.edicionId, montoTotal: Number(form.get('montoTotal')), descuento: Number(form.get('descuento') || 0) })
      setNotice('Matrícula registrada correctamente.')
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : 'No fue posible registrar la matrícula.')
    } finally {
      setSaving(false)
    }
  }
  const receivedCount = requiredDocuments.filter((type) => documentFor(type)?.recibido).length
  const verifiedCount = requiredDocuments.filter((type) => documentFor(type)?.verificado).length

  return <section className="dashboard-content applications-page">
    <header className="applications-header">
      <div><p className="eyebrow">Admisiones</p><h1>Postulaciones</h1></div>
      {!selected && <div className="applications-header__actions">
        <button aria-expanded={filtersVisible} aria-label={filtersVisible ? 'Contraer filtros' : 'Mostrar filtros'} className={`icon-action ${filtersVisible ? 'icon-action--active' : ''}`} onClick={() => setFiltersVisible((visible) => !visible)} title={filtersVisible ? 'Contraer filtros' : 'Mostrar filtros'} type="button"><AppIcon name="filter" size={18} /></button>
        <button aria-label="Actualizar postulaciones" className="icon-action" onClick={() => load()} title="Actualizar" type="button"><AppIcon name="setting" size={18} /></button>
      </div>}
    </header>
    {!selected && <div className={`applications-filter-region ${filtersVisible ? 'is-visible' : 'is-collapsed'}`}>
      {filtersVisible && <form className="applications-filters" onSubmit={(event) => {
        event.preventDefault()
        if (filters.desde && filters.hasta && filters.desde > filters.hasta) {
          setError('La fecha final no puede ser anterior a la fecha inicial.')
          return
        }
        load()
      }}>
        <select aria-label="Filtrar por estado" value={filters.estado} onChange={(event) => setFilters({ ...filters, estado: event.target.value })}><option value="">Todos los estados</option>{Object.entries(statusLabels).map(([value, label]) => <option key={value} value={value}>{label}</option>)}</select>
        <select aria-label="Filtrar por programa" value={filters.programaId} onChange={(event) => setFilters({ ...filters, programaId: event.target.value, edicionId: '' })}><option value="">Todos los programas</option>{programs.map((program) => <option key={program.id} value={program.id}>{program.nombre}</option>)}</select>
        <select aria-label="Filtrar por edición" disabled={!filters.programaId} value={filters.edicionId} onChange={(event) => setFilters({ ...filters, edicionId: event.target.value })}><option value="">Todas las ediciones</option>{editions.map((edition) => <option key={edition.id} value={edition.id}>{edition.codigo}</option>)}</select>
        <label className="application-date"><span>Desde</span><input aria-label="Desde" type="date" value={filters.desde} onChange={(event) => setFilters({ ...filters, desde: event.target.value })} /></label>
        <label className="application-date"><span>Hasta</span><input aria-label="Hasta" type="date" value={filters.hasta} onChange={(event) => setFilters({ ...filters, hasta: event.target.value })} /></label>
        <button aria-label="Aplicar filtros" className="icon-action applications-filters__apply" title="Aplicar filtros" type="submit"><AppIcon name="filter-apply" size={18} /></button>
        <button aria-label="Limpiar todos los filtros" className="icon-action" onClick={() => { setFilters(emptyFilters); setError(''); load(emptyFilters) }} title="Limpiar todos los filtros" type="button"><AppIcon name="filter-remove" size={18} /></button>
      </form>}
    </div>}
    {(error || notice) && <div className="applications-feedback">{error && <p className="notice" role="alert">{error}</p>}{notice && <p className="application-notice" role="status">{notice}</p>}</div>}
    <div className="applications-workspace">
      {!selected ? <article className="applications-list panel-card">
        <header className="applications-panel-heading"><div><h2>Expedientes</h2></div></header>
        {loading ? <p className="empty-state">Cargando postulaciones…</p> : items.length ? <div className="applications-table" role="list">
          <div className="applications-table__heading" aria-hidden="true"><span>Postulante</span><span>Programa y edición</span><span>Estado</span><span>Fecha</span><span>Acciones</span></div>
          {visibleItems.map((item, index) => <div className="applications-table__row" key={item.id ?? `postulacion-${index}`}>
            <span><strong>{item.postulante ?? 'Postulante sin nombre'}</strong><small>{item.correo ?? item.celular ?? 'Sin contacto registrado'}</small></span>
            <span><strong>{item.programa ?? 'Programa no definido'}</strong><small>{item.edicion ?? 'Edición no definida'}</small></span>
            <span className={`application-status application-status--${String(item.estado ?? '').toLowerCase()}`}>{readableStatus(item.estado)}</span>
            <time dateTime={item.fechaPostulacion}>{formatDate(item.fechaPostulacion)}</time>
            <button aria-label={`Editar postulación de ${item.postulante ?? 'postulante'}`} className="row-icon-action" onClick={() => choose(item)} title="Editar expediente" type="button"><AppIcon name="edit" size={17} /></button>
          </div>)}
        </div> : <div className="applications-empty"><AppIcon name="document-text" size={28} /><strong>No hay postulaciones para mostrar</strong><span>Ajusta los filtros o vuelve a intentarlo más tarde.</span></div>}
        {!loading && items.length > 0 && <Pagination itemLabel="postulaciones" onPageChange={setPage} page={currentPage} pageSize={pageSize} total={items.length} />}
      </article> : <aside className="application-detail panel-card" aria-live="polite">
        <header className="application-detail__header"><button aria-label="Volver al listado" className="application-detail__back" onClick={() => setSelected(null)} title="Volver al listado" type="button"><AppIcon name="arrow-left-01" size={18} /></button><div><p className="eyebrow">Expediente de admisión</p><h2>{selected.postulante}</h2><p>{selected.programa} · {selected.edicion}</p></div><span className={`application-status application-status--${String(selected.estado ?? '').toLowerCase()}`}>{readableStatus(selected.estado)}</span></header>
        {loadingDocuments ? <p className="empty-state">Cargando documentación…</p> : <div className="application-detail__body">
          <section className="application-documents"><header><div><h3>Documentación</h3><p>{verifiedCount}/{requiredDocuments.length} verificados · {receivedCount}/{requiredDocuments.length} recibidos</p></div><span className="document-progress" style={{ '--document-progress': `${(verifiedCount / requiredDocuments.length) * 100}%` }} /></header><div className="documents-list">{requiredDocuments.map((type) => { const document = documentFor(type); const status = document?.verificado ? 'Verificado' : document?.recibido ? 'Pendiente de verificación' : 'Pendiente'; return <article className="document-item" key={type}><div><strong>{documentNames[type]}</strong><small className={document?.verificado ? 'is-complete' : ''}>{status}</small></div><div className="document-item__actions"><label className="document-upload" title={`Cargar ${documentNames[type]}`}><span>Adjuntar</span><input accept=".pdf,.jpg,.jpeg,.png,.doc,.docx" disabled={saving} onChange={(event) => upload(type, event.target.files?.[0])} type="file" /></label><label className="document-check"><input checked={Boolean(document?.recibido)} onChange={(event) => setReceived(type, event.target.checked)} type="checkbox" /><span>Recibido</span></label>{canDecide && <label className="document-check"><input checked={Boolean(document?.verificado)} disabled={!document?.recibido} onChange={(event) => verify(type, event.target.checked)} type="checkbox" /><span>Validar</span></label>}</div></article> })}</div></section>
          {canDecide && <form className="application-decision" onSubmit={decide}><div><h3>Decisión de admisión</h3><p>Registra una decisión trazable antes de avanzar a matrícula.</p></div><select aria-label="Estado de admisión" value={decision.estado} onChange={(event) => setDecision({ ...decision, estado: event.target.value })}>{Object.entries(statusLabels).map(([value, label]) => <option key={value} value={value}>{label}</option>)}</select><textarea aria-label="Observaciones de evaluación" onChange={(event) => setDecision({ ...decision, observaciones: event.target.value })} placeholder="Observaciones de evaluación (opcional)" value={decision.observaciones} />{decision.estado === 'ADMITIDA' && <label className="formal-authorization"><input checked={decision.autorizacionFormal} onChange={(event) => setDecision({ ...decision, autorizacionFormal: event.target.checked })} type="checkbox" /><span>Confirmo que existe autorización formal para admitir a este postulante.</span></label>}<button className="primary-button" disabled={saving || (decision.estado === 'ADMITIDA' && !decision.autorizacionFormal)} type="submit">{saving ? 'Guardando…' : 'Guardar decisión'}</button></form>}
          {selected.estado === 'ADMITIDA' && canEnroll && <form className="application-enrollment" onSubmit={enroll}><div><h3>Registrar matrícula</h3><p>Formaliza el ingreso y genera la programación financiera.</p></div><div className="application-enrollment__fields"><label>Monto total (BOB)<input min="0" name="montoTotal" required step="0.01" type="number" /></label><label>Descuento autorizado<input min="0" name="descuento" step="0.01" type="number" /></label><button className="secondary-button" disabled={saving} type="submit">Registrar matrícula</button></div></form>}
        </div>}
      </aside>}
    </div>
  </section>
}
