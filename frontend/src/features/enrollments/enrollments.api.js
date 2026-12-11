import { apiRequest } from '../../core/http/api-client'

export const getEnrollments = () => apiRequest('/matriculas')
export const getInstallments = (enrollmentId) => apiRequest(`/matriculas/${enrollmentId}/cuotas`)
export const getInstallmentPayments = (installmentId) => apiRequest(`/cuotas/${installmentId}/pagos`)
export const registerInstallmentPayment = (installmentId, body) => apiRequest(`/cuotas/${installmentId}/pagos/registrar`, { method: 'POST', body })
export const createEnrollment = (opportunityId, body) => apiRequest(`/oportunidades/${opportunityId}/matricula`, { method: 'POST', body })
