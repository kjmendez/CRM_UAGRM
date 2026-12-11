import { useEffect, useState } from 'react'
import { getSession } from '../../core/auth/session'
import { ApiError } from '../../core/http/api-client'
import { getEnrollments, getInstallmentPayments, getInstallments, registerInstallmentPayment } from './enrollments.api'
import './enrollments.css'

const money = (value, currency = 'BOB') => new Intl.NumberFormat('es-BO', { style: 'currency', currency }).format(Number(value ?? 0))
const date = new Intl.DateTimeFormat('es-BO', { dateStyle: 'medium' })
const messageFor = (cause, fallback) => cause instanceof ApiError ? cause.message : fallback

export default function EnrollmentsPage() {
  const [items, setItems] = useState([])
  const [selected, setSelected] = useState(null)
  const [installments, setInstallments] = useState([])
  const [selectedInstallment, setSelectedInstallment] = useState(null)
  const [payments, setPayments] = useState([])
  const [loading, setLoading] = useState(true)
  const [loadingInstallments, setLoadingInstallments] = useState(false)
  const [loadingPayments, setLoadingPayments] = useState(false)
  const [savingPayment, setSavingPayment] = useState(false)
  const [error, setError] = useState('')
  const [notice, setNotice] = useState('')
  const role = getSession()?.usuario?.rol
  const canRegisterPayments = ['ADMIN', 'DIRECTOR'].includes(role)

  const load = () => { setLoading(true); setError(''); getEnrollments().then((data) => setItems(data ?? [])).catch((cause) => setError(messageFor(cause, 'No fue posible cargar las matrículas.'))).finally(() => setLoading(false)) }
  useEffect(() => { const timer = setTimeout(load, 0); return () => clearTimeout(timer) }, [])
  const select = (enrollment) => { setSelected(enrollment); setSelectedInstallment(null); setPayments([]); setLoadingInstallments(true); setError(''); setNotice(''); getInstallments(enrollment.id).then((data) => setInstallments(data ?? [])).catch((cause) => setError(messageFor(cause, 'No fue posible cargar las cuotas.'))).finally(() => setLoadingInstallments(false)) }
  const selectInstallment = (installment) => { setSelectedInstallment(installment); setLoadingPayments(true); setError(''); setNotice(''); getInstallmentPayments(installment.id).then((data) => setPayments(data ?? [])).catch((cause) => setError(messageFor(cause, 'No fue posible cargar los pagos de la cuota.'))).finally(() => setLoadingPayments(false)) }
  const registerPayment = async (event) => {
    event.preventDefault()
    if (!selectedInstallment) return
    const form = new FormData(event.currentTarget)
    const amount = Number(form.get('monto'))
    const balance = Number(selectedInstallment.monto) - Number(selectedInstallment.montoPagado)
    if (!Number.isFinite(amount) || amount <= 0 || amount > balance) { setError('Ingresa un importe mayor a cero y que no exceda el saldo de la cuota.'); return }
    const fechaPago = form.get('fechaPago'); const metodoPago = String(form.get('metodoPago') ?? '').trim(); const referenciaPago = String(form.get('referenciaPago') ?? '').trim()
    setSavingPayment(true); setError(''); setNotice('')
    try {
      await registerInstallmentPayment(selectedInstallment.id, { monto: amount, ...(fechaPago ? { fechaPago } : {}), ...(metodoPago ? { metodoPago } : {}), ...(referenciaPago ? { referenciaPago } : {}) })
      const paid = Number(selectedInstallment.montoPagado) + amount
      const status = paid >= Number(selectedInstallment.monto) ? 'PAGADA' : 'PARCIAL'
      setInstallments((values) => values.map((item) => item.id === selectedInstallment.id ? { ...item, montoPagado: paid, estado: status } : item))
      setSelectedInstallment((item) => ({ ...item, montoPagado: paid, estado: status }))
      setPayments(await getInstallmentPayments(selectedInstallment.id)); setNotice('Pago registrado correctamente.'); event.currentTarget.reset()
    } catch (cause) { setError(messageFor(cause, 'No fue posible registrar el pago.')) } finally { setSavingPayment(false) }
  }

  return <section className="dashboard-content"><div className="page-heading page-heading--inline"><div><p className="eyebrow">Gestión académica</p><h1>Matrículas y cuotas</h1><p>Consulta el estado académico y financiero de cada matrícula.</p></div><button className="secondary-button" onClick={load} type="button">Actualizar</button></div>{error && <p className="notice" role="alert">{error}</p>}{notice && <p className="success-notice" role="status">{notice}</p>}<div className="dashboard-grid"><article className="panel-card opportunity-table"><header className="panel-heading"><div><h2>Matrículas</h2><p>{items.length} registros disponibles</p></div></header>{loading ? <p className="empty-state">Cargando matrículas…</p> : items.length ? <div className="compact-list">{items.map((item) => <button className={`enrollment-row ${selected?.id === item.id ? 'enrollment-row--selected' : ''}`} key={item.id} onClick={() => select(item)} type="button"><span><strong>{item.contacto}</strong><small>{item.programa} · {date.format(new Date(item.fechaMatricula))}</small></span><span><strong>{money(Number(item.montoTotal) - Number(item.descuento), item.moneda)}</strong><small>{item.estado}</small></span></button>)}</div> : <p className="empty-state">No hay matrículas registradas.</p>}</article><article className="panel-card"><header className="panel-heading"><div><h2>{selected ? `Cuotas de ${selected.contacto}` : 'Detalle de cuotas'}</h2><p>{selected ? 'Selecciona una cuota para ver su historial y gestionar pagos.' : 'Selecciona una matrícula para consultar su plan de pagos.'}</p></div></header>{loadingInstallments ? <p className="empty-state">Cargando cuotas…</p> : selected && installments.length ? <div className="compact-list">{installments.map((item) => <button className={`installment-row ${selectedInstallment?.id === item.id ? 'installment-row--selected' : ''}`} key={item.id} onClick={() => selectInstallment(item)} type="button"><span><strong>Cuota {item.numero} · {item.concepto}</strong><small>Vence {date.format(new Date(item.fechaVencimiento))} · Pagado {money(item.montoPagado, selected.moneda)}</small></span><span className={item.estado === 'PAGADA' ? 'due-date' : item.estado === 'PARCIAL' ? 'status-pill' : 'due-date due-date--overdue'}>{money(item.monto, selected.moneda)} · {item.estado}</span></button>)}</div> : <p className="empty-state">{selected ? 'Esta matrícula no tiene cuotas registradas.' : 'Sin matrícula seleccionada.'}</p>}</article></div>{selectedInstallment && <article className="panel-card payment-panel"><header className="panel-heading"><div><h2>Pagos · cuota {selectedInstallment.numero}</h2><p>Saldo pendiente: {money(Number(selectedInstallment.monto) - Number(selectedInstallment.montoPagado), selected?.moneda)}</p></div></header>{canRegisterPayments && selectedInstallment.estado !== 'PAGADA' && <form className="payment-form" onSubmit={registerPayment}><input name="monto" required min="0.01" max={Math.max(0, Number(selectedInstallment.monto) - Number(selectedInstallment.montoPagado))} placeholder="Importe pagado (Bs)" step="0.01" type="number" /><input aria-label="Fecha de pago" defaultValue={new Date().toISOString().slice(0, 10)} name="fechaPago" type="date" /><select defaultValue="" name="metodoPago"><option value="">Método de pago</option><option value="EFECTIVO">Efectivo</option><option value="TRANSFERENCIA">Transferencia</option><option value="QR">QR</option><option value="TARJETA">Tarjeta</option><option value="OTRO">Otro</option></select><input maxLength="160" name="referenciaPago" placeholder="Referencia o comprobante" /><button className="primary-button" disabled={savingPayment} type="submit">{savingPayment ? 'Registrando…' : 'Registrar pago'}</button></form>}{!canRegisterPayments && <p className="empty-state">Solo Administración o Dirección pueden registrar pagos.</p>}{loadingPayments ? <p className="empty-state">Cargando historial…</p> : payments.length ? <div className="compact-list payment-history">{payments.map((payment) => <div className="compact-list__row" key={payment.id}><div><strong>{money(payment.monto, selected?.moneda)} · {payment.metodoPago ?? 'Sin método'}</strong><small>{date.format(new Date(payment.fechaPago))}{payment.referenciaPago ? ` · ${payment.referenciaPago}` : ''}{payment.registradoPor ? ` · ${payment.registradoPor}` : ''}</small></div></div>)}</div> : <p className="empty-state">Aún no hay pagos registrados para esta cuota.</p>}</article>}</section>
}
