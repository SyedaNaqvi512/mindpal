import { Area, AreaChart, ResponsiveContainer } from 'recharts'
import type { DayCount } from './types'

export default function Spark({ data }: { data: DayCount[] }) {
  return (
    <ResponsiveContainer width="100%" height="100%">
      <AreaChart data={data} margin={{ top: 2, right: 0, left: 0, bottom: 2 }}>
        <Area type="monotone" dataKey="count" stroke="var(--tone)" strokeWidth={1.8} fill="var(--tone)" fillOpacity={0.12} isAnimationActive={false} />
      </AreaChart>
    </ResponsiveContainer>
  )
}
