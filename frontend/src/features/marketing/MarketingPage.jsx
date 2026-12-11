import { useEffect, useState } from 'react'
import { ApiError } from '../../core/http/api-client'
import { createCampaign, getCampaignPerformance, getCampaigns, getSourcePerformance, getSources, updateCampaign } from './marketing.api'

const emptyCampaign = { nombre: '', fuenteId: '', presupuesto: '', utmCampaign: '' }
const money = (amount) => new Intl.NumberFormat('es-BO', { style: 'currency', currency: 'BOB' }).format(Number(amount ?? 0))

export default function MarketingPage() {
  const [campaigns, setCampaigns] = useState([])
  const [sources, setSources] = useState([])
  const [sourcePerformance, setSourcePerformance] = useState([])
  const [performance, setPerformance] = useState({})
  const [form, setForm] = useState(emptyCampaign)
  const [creating, setCreating] = useState(false)
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState('')

  const load = () => {
    setLoading(true)
    setError('')
    Promise.all([getCampaigns(), getSources(), getSourcePerformance()])
      .then(async ([campaignData, sourceData, sourceMetrics]) => {
        const currentCampaigns = campaignData ?? []
        setCampaigns(currentCampaigns)
        setSources(sourceData ?? [])
        setSourcePerformance(sourceMetrics ?? [])
        const metrics = await Promise.all(currentCampaigns.map(async (campaign) => [campaign.id, await getCampaignPerformance(campaign.id)]))
        setPerformance(Object.fromEntries(metrics))
      })
      .catch((cause) => setError(cause instanceof ApiError ? cause.message : 'No fue posible cargar la información de marketing.'))
      .finally(() => setLoading(false))
  }

  useEffect(() => { const timer = setTimeout(load, 0); return () => clearTimeout(timer) }, [])
  const submit = async (event) => {
    event.preventDefault()
    try {
      await createCampaign({ nombre: form.nombre, fuenteId: Number(form.fuenteId), presupuesto: form.presupuesto ? Number(form.presupuesto) : null, utmCampaign: form.utmCampaign || null })
      setForm(emptyCampaign); setCreating(false); load()
    } catch (cause) { setError(cause instanceof ApiError ? cause.message : 'No fue posible crear la campaña.') }
  }
  const toggle = async (campaign) => {
    try {
      await updateCampaign(campaign.id, { activo: !campaign.activo })
      setCampaigns((items) => items.map((item) => item.id === campaign.id ? { ...item, activo: !item.activo } : item))
    } catch (cause) { setError(cause instanceof ApiError ? cause.message : 'No fue posible actualizar la campaña.') }
  }

  const totalSpend = campaigns.reduce((total, campaign) => total + Number(performance[campaign.id]?.gastoReal ?? campaign.gastoReal ?? 0), 0)
  return <section className="dashboard-content"><div className="page-heading page-heading--inline"><div><p className="eyebrow">Marketing y captación</p><h1>Campañas de admisión</h1><p>Convierte la inversión en oportunidades, postulaciones y matrículas.</p></div><div className="table-actions"><button className="secondary-button" onClick={load} type="button">Actualizar</button><button className="primary-button" type="button" onClick={() => setCreating((value) => !value)}>{creating ? 'Cancelar' : 'Nueva campaña'}</button></div></div>{creating && <form className="panel-card campaign-form" onSubmit={submit}><input required placeholder="Nombre de campaña" value={form.nombre} onChange={(event) => setForm({ ...form, nombre: event.target.value })} /><select required value={form.fuenteId} onChange={(event) => setForm({ ...form, fuenteId: event.target.value })}><option value="">Seleccione una fuente</option>{sources.map((source) => <option key={source.id} value={source.id}>{source.nombre}</option>)}</select><input min="0" placeholder="Presupuesto (Bs)" type="number" value={form.presupuesto} onChange={(event) => setForm({ ...form, presupuesto: event.target.value })} /><input placeholder="UTM campaign" value={form.utmCampaign} onChange={(event) => setForm({ ...form, utmCampaign: event.target.value })} /><button className="primary-button" type="submit">Guardar campaña</button></form>}{error && <p className="notice" role="alert">{error}</p>}<div className="metric-grid"><article><span>Campañas activas</span><strong>{campaigns.filter((campaign) => campaign.activo).length}</strong><small>Captación en curso</small></article><article><span>Inversión registrada</span><strong>{money(totalSpend)}</strong><small>Gasto real acumulado</small></article><article><span>Fuentes disponibles</span><strong>{sources.length}</strong><small>Canales de origen</small></article></div><article className="panel-card opportunity-table">{loading ? <p className="empty-state">Cargando campañas…</p> : <><header className="panel-heading"><div><h2>Desempeño de campañas</h2><p>Costos y conversiones obtenidos desde el CRM.</p></div></header><div className="opportunity-row opportunity-row--heading marketing-row"><span>Campaña</span><span>Oportunidades</span><span>Postulaciones</span><span>Matrículas</span><span>Inversión</span><span /></div>{campaigns.map((campaign) => { const metric = performance[campaign.id]; return <div className="opportunity-row marketing-row" key={campaign.id}><div><strong>{campaign.nombre}</strong><small>{sources.find((source) => source.id === campaign.fuenteId)?.nombre ?? '—'} · {metric?.conversionMatricula ?? 0}% matrícula</small></div><span>{metric?.oportunidades ?? '—'}</span><span>{metric?.postulaciones ?? '—'}</span><span>{metric?.matriculas ?? '—'}</span><span>{money(metric?.gastoReal ?? campaign.gastoReal)}</span><button className={campaign.activo ? 'task-complete' : 'secondary-button'} onClick={() => toggle(campaign)} type="button">{campaign.activo ? 'Pausar' : 'Activar'}</button></div>})}</>}</article><article className="panel-card marketing-sources"><header className="panel-heading"><div><h2>Rendimiento por fuente</h2><p>Comparativo de canales de captación.</p></div></header><div className="compact-list">{sourcePerformance.map((source) => <div className="compact-list__row" key={source.id}><div><strong>{source.nombre}</strong><small>{source.oportunidades} oportunidades · {source.postulaciones} postulaciones · {source.matriculas} matrículas</small></div><span className="status-pill">{source.conversionMatricula}%</span></div>)}</div></article></section>
}
