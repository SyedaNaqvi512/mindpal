import { useState } from 'react'
import { Link } from 'react-router-dom'
import { api } from '../api'
import { DayArea, DayBars } from '../charts'
import type { Overview as O } from '../types'
import { Card, CountUp, DaysPicker, greeting, Hero, State, Stat, todayLabel, useLoad } from '../ui'

const sum = (a: { count: number }[]) => a.reduce((s, x) => s + x.count, 0)

export default function Overview() {
  const [days, setDays] = useState(14)
  const { data, error, loading, reload } = useLoad(() => api<O>(`/admin/overview?days=${days}`), [days])

  return (
    <>
      <Hero title={`${greeting()}, Admin`} sub={todayLabel()}>
        <DaysPicker value={days} onChange={setDays} />
      </Hero>

      <div className="body">
        <State loading={loading && !data} error={error} retry={reload} skeleton="stats" />
        {data && (
          <>
            <section className="pulse" aria-label="Active today">
              <div className="pulse-text">
                <span className="pulse-k">Active today</span>
                <strong className="pulse-n"><CountUp value={data.activeToday} /></strong>
                <p>of {data.totalUsers.toLocaleString('en-US')} people with an account</p>
                <p className="sub">Signed in or refreshed since midnight, Pakistan time.</p>
              </div>
              <div className="pulse-art">
                <DayArea dark tall data={data.dailyActiveUsers} name="Active users" color="#f98c45" />
              </div>
            </section>

            <div className="stats">
              <Stat tone="violet" label="Total users" value={data.totalUsers} hint={`${data.activeUsers} active accounts`} />
              <Stat tone="ember" label={`New in ${data.days} days`} value={sum(data.newRegistrations)} trend={data.newRegistrations} />
              <Stat tone="teal" label={`Reflections in ${data.days} days`} value={sum(data.reflectionsPerDay)} trend={data.reflectionsPerDay} />
              <Stat tone="rose" label="Suspended" value={data.suspendedUsers} hint={data.suspendedUsers ? 'can be reactivated' : 'none right now'} />
            </div>

            <div className="grid asym">
              <Card title="New registrations" note={`last ${data.days} days`}><DayBars data={data.newRegistrations} name="Registrations" color="var(--c2)" /></Card>
              <Card title="Needs your attention">
                <div className="attn">
                  <Link to="/users">
                    <span className={`attn-n${data.pendingDeletion ? ' on' : ''}`}><CountUp value={data.pendingDeletion} /></span>
                    <span className="attn-t"><b>Deletion requests</b><span>{data.pendingDeletion ? 'Waiting for you to process' : 'Nothing waiting'}</span></span>
                    <span className="attn-go">View</span>
                  </Link>
                  <Link to="/users">
                    <span className={`attn-n${data.suspendedUsers ? ' on' : ''}`}><CountUp value={data.suspendedUsers} /></span>
                    <span className="attn-t"><b>Suspended accounts</b><span>{data.suspendedUsers ? 'Can be reactivated' : 'None right now'}</span></span>
                    <span className="attn-go">View</span>
                  </Link>
                </div>
              </Card>
              <Card title="Reflections per day" note="successful AI reflections" wide><DayArea data={data.reflectionsPerDay} name="Reflections" color="var(--c3)" /></Card>
            </div>
          </>
        )}
      </div>
    </>
  )
}
