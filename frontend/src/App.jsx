import { useEffect, useState } from 'react'
import { BrowserRouter, Navigate, Outlet, Route, Routes, useLocation } from 'react-router-dom'
import { getSession, hasSession, initializeSession, subscribeToSession } from './core/auth/session'
import DashboardLayout from './app/DashboardLayout'
import LoginPage from './features/auth/LoginPage'
import DashboardHome from './features/dashboard/DashboardHome'
import OpportunitiesPage from './features/opportunities/OpportunitiesPage'
import TasksPage from './features/tasks/TasksPage'
import ContactsPage from './features/contacts/ContactsPage'
import ApplicationsPage from './features/applications/ApplicationsPage'
import MarketingPage from './features/marketing/MarketingPage'
import ReportsPage from './features/reports/ReportsPage'
import EnrollmentsPage from './features/enrollments/EnrollmentsPage'
import EventsPage from './features/events/EventsPage'
import SegmentsPage from './features/segments/SegmentsPage'
import UsersPage from './features/users/UsersPage'
import AccountPage from './features/account/AccountPage'
import ProgramsPage from './features/programs/ProgramsPage'
import AuditPage from './features/audit/AuditPage'
import AlertsPage from './features/alerts/AlertsPage'
import './App.css'
import './assets/brand/brand-overrides.css'
import './features/auth/login-redesign.css'
import './app/dashboard-navigation.css'
import './app/sidebar-refinement.css'
import './app/sidebar-refinement-overrides.css'
import './features/marketing/marketing.css'

function ProtectedRoute() {
  const [checking, setChecking] = useState(true); const [, rerender] = useState(0); const location = useLocation()
  useEffect(() => { const unsubscribe = subscribeToSession(() => rerender((value) => value + 1)); void initializeSession().finally(() => setChecking(false)); return unsubscribe }, [])
  if (checking) return <main className="session-loading">Verificando sesión…</main>
  return hasSession() ? <DashboardLayout /> : <Navigate to="/login" replace state={{ from: location.pathname }} />
}
function RoleRoute({ roles }) { return roles.includes(getSession()?.usuario?.rol) ? <Outlet /> : <Navigate to="/dashboard" replace /> }
export default function App() { return <BrowserRouter><Routes><Route path="/login" element={<LoginPage />} /><Route element={<ProtectedRoute />}><Route path="/dashboard" element={<Outlet />}><Route index element={<DashboardHome />} /><Route path="oportunidades" element={<OpportunitiesPage />} /><Route path="contactos" element={<ContactsPage />} /><Route path="tareas" element={<TasksPage />} /><Route path="alertas" element={<AlertsPage />} /><Route path="postulaciones" element={<ApplicationsPage />} /><Route path="matriculas" element={<EnrollmentsPage />} /><Route element={<RoleRoute roles={['ADMIN', 'DIRECTOR', 'MARKETING']} />}><Route path="campanas" element={<MarketingPage />} /><Route path="eventos" element={<EventsPage />} /><Route path="audiencias" element={<SegmentsPage />} /></Route><Route element={<RoleRoute roles={['ADMIN', 'DIRECTOR']} />}><Route path="usuarios" element={<UsersPage />} /><Route path="programas" element={<ProgramsPage />} /><Route path="auditoria" element={<AuditPage />} /></Route><Route path="mi-cuenta" element={<AccountPage />} /><Route path="reportes" element={<ReportsPage />} /></Route></Route><Route path="*" element={<Navigate to="/dashboard" replace />} /></Routes></BrowserRouter> }
