import { lazy, StrictMode, Suspense } from 'react'
import { createRoot } from 'react-dom/client'
import { HashRouter, Navigate, Route, Routes } from 'react-router-dom'
import './index.css'
import { AuthProvider, useAuth } from './auth'
import { ToastProvider } from './ui'
import Shell from './Shell'
import Login from './pages/Login'
const Overview = lazy(() => import('./pages/Overview'))
const Users = lazy(() => import('./pages/Users'))
const Ai = lazy(() => import('./pages/Ai'))
const SafetyExercises = lazy(() => import('./pages/SafetyExercises'))
const HealthPage = lazy(() => import('./pages/Health'))

function Gate() {
  const { state } = useAuth()
  if (state.status === 'loading') return <div className="state full"><span className="spinner" /> Loading…</div>
  if (state.status === 'out') return <Login />
  return (
    <Suspense fallback={<div className="state full"><span className="spinner" /> Loading…</div>}>
    <Routes>
      <Route element={<Shell />}>
        <Route index element={<Overview />} />
        <Route path="users" element={<Users />} />
        <Route path="ai" element={<Ai />} />
        <Route path="safety" element={<SafetyExercises />} />
        <Route path="health" element={<HealthPage />} />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Route>
    </Routes>
    </Suspense>
  )
}

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <HashRouter>
      <ToastProvider>
        <AuthProvider>
          <Gate />
        </AuthProvider>
      </ToastProvider>
    </HashRouter>
  </StrictMode>,
)
