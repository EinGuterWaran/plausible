// Plausible Plus: funnel report for the Community Edition dashboard.
// Rendered in the "Funnels" tab of the Behaviours section.
import React, { useEffect, useState } from 'react'
import * as api from '../api'
import * as url from '../util/url'
import { useSiteContext } from '../site-context'
import { useQueryContext } from '../query-context'

const numberFormat = (n) => Number(n).toLocaleString('en-US')
const percent = (n) =>
  `${Number(n).toLocaleString('en-US', { maximumFractionDigits: 1 })}%`

export default function Funnel({ funnelName }) {
  const site = useSiteContext()
  const { query } = useQueryContext()
  const [state, setState] = useState({ loading: true, data: null, error: null })

  const funnel = site.funnels.find((f) => f.name === funnelName)

  useEffect(() => {
    if (!funnel) return
    let cancelled = false
    setState((s) => ({ ...s, loading: true, error: null }))
    api
      .get(url.apiPath(site, `/funnels/${funnel.id}`), query)
      .then((data) => {
        if (!cancelled) setState({ loading: false, data, error: null })
      })
      .catch((error) => {
        if (!cancelled) setState({ loading: false, data: null, error })
      })
    return () => {
      cancelled = true
    }
  }, [funnel && funnel.id, query, site])

  if (!funnel) return null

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
        Could not load this funnel.
      </div>
    )
  }

  const data = state.data
  const unit = data.unit === 'visitors' ? 'visitors' : 'visits'

  return (
    <div className={state.loading ? 'opacity-50' : ''}>
      <div className="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1 mb-4 mt-3">
        <h4 className="font-medium text-gray-900 dark:text-gray-100">{data.name}</h4>
        <p className="text-sm text-gray-500 dark:text-gray-400">
          {data.steps.length}-step funnel ·{' '}
          <span className="font-medium text-gray-900 dark:text-gray-100">
            {percent(data.conversion_rate)}
          </span>{' '}
          conversion rate · {numberFormat(data.converted)} of{' '}
          {numberFormat(data.entered)} {unit}
        </p>
      </div>
      {data.filters_ignored && (
        <p className="text-xs text-gray-500 dark:text-gray-400 mb-3">
          Funnels ignore the dashboard filters and always use all traffic of the period.
        </p>
      )}
      <div className="flex flex-col gap-3">
        {data.steps.map((step, i) => {
          const width = data.entered
            ? Math.max((step.count / data.entered) * 100, step.count ? 0.5 : 0)
            : 0
          return (
            <div key={i}>
              <div className="flex items-center justify-between gap-4 text-sm mb-1">
                <span className="truncate text-gray-900 dark:text-gray-100">
                  <span className="text-gray-500 dark:text-gray-400">{i + 1}.</span>{' '}
                  {step.label}
                </span>
                <span className="whitespace-nowrap text-gray-900 dark:text-gray-100">
                  <span className="font-medium">{numberFormat(step.count)}</span>
                  <span className="text-gray-500 dark:text-gray-400">
                    {' '}
                    · {percent(step.conversion_rate)}
                  </span>
                  {i > 0 && step.dropoff > 0 && (
                    <span className="text-red-500 dark:text-red-400">
                      {' '}
                      · −{numberFormat(step.dropoff)} ({percent(step.dropoff_rate)})
                    </span>
                  )}
                </span>
              </div>
              {step.warning && (
                <div className="text-xs text-red-500 dark:text-red-400 mb-1">{step.warning}</div>
              )}
              <div className="w-full h-7 rounded-sm bg-gray-100 dark:bg-gray-850 overflow-hidden">
                <div
                  className="h-full rounded-sm bg-indigo-500/80 dark:bg-indigo-500/70 transition-all duration-300"
                  style={{ width: `${width}%` }}
                />
              </div>
            </div>
          )
        })}
      </div>
    </div>
  )
}
