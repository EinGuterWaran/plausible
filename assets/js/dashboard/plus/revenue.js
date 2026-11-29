// Plausible Plus: revenue report for the Community Edition dashboard.
// Rendered in the "Revenue" tab of the Behaviours section.
import React, { useEffect, useState } from 'react'
import * as api from '../api'
import * as url from '../util/url'
import { useSiteContext } from '../site-context'
import { useQueryContext } from '../query-context'

const BREAKDOWNS = [
  ['goal', 'Goal'],
  ['source', 'Source'],
  ['channel', 'Channel'],
  ['utm_campaign', 'Campaign'],
  ['page', 'Page'],
  ['country', 'Country']
]

function money(amount, currency) {
  try {
    return Number(amount).toLocaleString('en-US', { style: 'currency', currency })
  } catch {
    return `${Number(amount).toLocaleString('en-US')} ${currency}`
  }
}

export default function Revenue() {
  const site = useSiteContext()
  const { query } = useQueryContext()
  const [breakdown, setBreakdown] = useState('goal')
  const [state, setState] = useState({ loading: true, data: null, error: null })

  useEffect(() => {
    let cancelled = false
    setState((s) => ({ ...s, loading: true, error: null }))
    api
      .get(url.apiPath(site, '/plus-revenue'), query, { breakdown })
      .then((data) => !cancelled && setState({ loading: false, data, error: null }))
      .catch((error) => !cancelled && setState({ loading: false, data: null, error }))
    return () => {
      cancelled = true
    }
  }, [query, site, breakdown])

  if (state.loading && !state.data) {
    return (
      <div className="mx-auto loading pt-24">
        <div></div>
      </div>
    )
  }

  if (state.error) {
    return (
      <div className="font-medium text-center text-gray-500 dark:text-gray-400 mt-44">
        Could not load revenue.
      </div>
    )
  }

  const data = state.data

  if (data.totals.length === 0) {
    return (
      <div className="text-center text-gray-500 dark:text-gray-400 py-12 px-4 text-sm">
        <p className="font-medium mb-2">No revenue tracked in this period</p>
        <p>
          Send revenue with your custom events, e.g.{' '}
          <code className="text-gray-700 dark:text-gray-300">
            {'plausible("Purchase", { revenue: { amount: 99.5, currency: "EUR" } })'}
          </code>
        </p>
      </div>
    )
  }

  const max = Math.max(...data.rows.map((r) => r.revenue), 1)
  const label = BREAKDOWNS.find(([key]) => key === breakdown)[1]

  return (
    <div className={state.loading ? 'opacity-50' : ''}>
      <div className="flex flex-wrap gap-x-8 gap-y-2 mt-3 mb-4">
        {data.totals.map((t) => (
          <div key={t.currency} className="flex gap-x-8">
            <div>
              <div className="text-xs font-bold tracking-wide text-gray-500 uppercase dark:text-gray-400">
                Total revenue
              </div>
              <div className="text-lg font-bold text-gray-900 dark:text-gray-100">
                {money(t.revenue, t.currency)}
              </div>
            </div>
            <div>
              <div className="text-xs font-bold tracking-wide text-gray-500 uppercase dark:text-gray-400">
                Average
              </div>
              <div className="text-lg font-bold text-gray-900 dark:text-gray-100">
                {money(t.average, t.currency)}
              </div>
            </div>
            <div>
              <div className="text-xs font-bold tracking-wide text-gray-500 uppercase dark:text-gray-400">
                Conversions
              </div>
              <div className="text-lg font-bold text-gray-900 dark:text-gray-100">
                {Number(t.conversions).toLocaleString('en-US')}
              </div>
            </div>
          </div>
        ))}
      </div>
      <div className="flex flex-wrap gap-x-3 gap-y-1 mb-3 text-xs font-medium">
        {BREAKDOWNS.map(([key, name]) => (
          <button
            key={key}
            onClick={() => setBreakdown(key)}
            className={
              key === breakdown
                ? 'text-indigo-600 dark:text-indigo-500 underline decoration-2 underline-offset-4'
                : 'text-gray-500 hover:text-gray-700 dark:text-gray-400 dark:hover:text-gray-300'
            }
          >
            {name}
          </button>
        ))}
      </div>
      <div className="flex items-center justify-between text-xs font-bold tracking-wide text-gray-500 dark:text-gray-400 mb-1">
        <span>{label}</span>
        <span className="flex gap-x-6">
          <span className="w-16 text-right">Conv.</span>
          <span className="w-24 text-right">Revenue</span>
        </span>
      </div>
      <div className="flex flex-col gap-y-1">
        {data.rows.map((row) => (
          <div key={row.name + row.currency} className="flex items-center justify-between text-sm">
            <div className="relative w-full h-8 mr-6">
              <div
                className="absolute top-0 left-0 h-full rounded-sm bg-green-50 dark:bg-gray-500/15"
                style={{ width: `${(row.revenue / max) * 100}%` }}
              />
              <span className="relative z-9 flex items-center h-full px-2 truncate text-gray-900 dark:text-gray-100">
                {row.name}
              </span>
            </div>
            <span className="flex gap-x-6 font-medium text-gray-900 dark:text-gray-100">
              <span className="w-16 text-right">{Number(row.conversions).toLocaleString('en-US')}</span>
              <span className="w-24 text-right">{money(row.revenue, row.currency)}</span>
            </span>
          </div>
        ))}
      </div>
    </div>
  )
}
