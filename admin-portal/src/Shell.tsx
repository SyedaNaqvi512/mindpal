import { useState } from 'react'
import { NavLink, Outlet } from 'react-router-dom'
import { useAuth } from './auth'
import { Icon } from './icons'
import { applyTheme, loadTheme, type Theme } from './theme'

export function Logo({ light }: { light?: boolean }) {
  return (
    <div className={`logo${light ? ' light' : ''}`}>
      <img src="/logo.png" width="36" height="36" alt="" />
      <span>MindPal <em>Admin</em></span>
    </div>
  )
}

const links: [string, string, string][] = [
  ['/', 'Overview', 'grid'],
  ['/users', 'Users', 'users'],
  ['/ai', 'AI & feedback', 'spark'],
  ['/safety', 'Safety & exercises', 'heart'],
  ['/health', 'System health', 'pulse'],
]

const nextTheme: Record<Theme, Theme> = { system: 'light', light: 'dark', dark: 'system' }
const themeLabel: Record<Theme, string> = { system: 'Theme: match device', light: 'Theme: light', dark: 'Theme: dark' }

export default function Shell() {
  const { state, signOut } = useAuth()
  const [open, setOpen] = useState(false)
  const [theme, setTheme] = useState<Theme>(loadTheme)
  const initial = (state.email ?? 'A')[0].toUpperCase()

  function cycle() {
    const t = nextTheme[theme]
    setTheme(t)
    applyTheme(t)
  }

  return (
    <div className="shell">
      <header className="topbar">
        <button className="icon-btn" aria-label="Open menu" onClick={() => setOpen(true)}><Icon name="menu" size={24} /></button>
        <Logo />
      </header>

      <aside className={`side${open ? ' open' : ''}`}>
        <div className="side-logo"><Logo light /></div>
        <nav onClick={() => setOpen(false)} aria-label="Main">
          {links.map(([to, label, icon]) => (
            <NavLink key={to} to={to} end={to === '/'} className={({ isActive }) => (isActive ? 'active' : '')}>
              <Icon name={icon} size={20} />{label}
            </NavLink>
          ))}
        </nav>
        <div className="side-note"><Icon name="shield" size={18} /><span>Counts only. Journal text never reaches this site.</span></div>
        <div className="side-foot">
          <span className="avatar">{initial}</span>
          <div className="who-me"><b>Administrator</b><span title={state.email}>{state.email}</span></div>
          <button className="icon-btn light" onClick={cycle} aria-label={themeLabel[theme]} title={themeLabel[theme]}>
            <Icon name={theme === 'dark' ? 'moon' : theme === 'light' ? 'sun' : 'eye'} size={19} />
          </button>
          <button className="icon-btn light" onClick={signOut} aria-label="Sign out" title="Sign out"><Icon name="out" size={19} /></button>
        </div>
      </aside>
      {open && <div className="scrim" onClick={() => setOpen(false)} />}

      <main className="content"><Outlet /></main>
    </div>
  )
}
