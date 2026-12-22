// Plausible Plus: visitor log and session journey for the Community Edition dashboard.
// Lists the sessions of the selected period (with all dashboard filters applied).
// A click on a session opens its journey: every pageview and custom event in order.
import React, { useEffect, useState } from 'react'
import * as api from '../api'
import * as url from '../util/url'
import { useSiteContext } from '../site-context'
import { useQueryContext } from '../query-context'
import { AppNavigationLink } from '../navigation/use-app-navigate'

const PAGE_SIZE = 50

function flag(countryCode) {
  if (!countryCode || countryCode.length !== 2) return ''
  return String.fromCodePoint(
    ...countryCode
      .toUpperCase()
      .split('')
      .map((c) => 127397 + c.charCodeAt(0))
  )
}

function formatDuration(seconds) {
  if (!seconds || seconds < 1) return '0s'
  const m = Math.floor(seconds / 60)
  const s = seconds % 60
  return m > 0 ? `${m}m ${s}s` : `${s}s`
}

// "2026-12-22T14:08:03" -> "14:08:03" (site time zone, as sent by the server)
function timeOf(iso) {
  return iso.slice(11, 19)
}

function dateOf(iso) {
  return iso.slice(0, 10)
}

export function HourBackLink() {
  const { query } = useQueryContext()
  if (query.period !== 'hour') return null

  return (
    <AppNavigationLink
      search={(search) => {
        const { hour, ...rest } = search
        void hour
        return { ...rest, period: 'day' }
      }}
      className="text-sm font-medium text-indigo-600 hover:text-indigo-800 dark:text-indigo-400 dark:hover:text-indigo-300"
    >
      &larr; Back to the whole day
    </AppNavigationLink>
  )
}

function Journey({ sessionId }) {
  const site = useSiteContext()
  const [state, setState] = useState({ loading: true, data: null, error: null })

  useEffect(() => {
    let cancelled = false
    api
      .get(url.apiPath(site, `/plus-sessions/${sessionId}`))
      .then(
        (data) => !cancelled && setState({ loading: false, data, error: null })
      )
      .catch(
        (error) => !cancelled && setState({ loading: false, data: null, error })
      )
    return () => {
      cancelled = true
    }
  }, [site, sessionId])

  if (state.loading) {
    return (
      <div className="px-4 py-3 text-sm text-gray-500">Loading journey...</div>
    )
  }
  if (state.error || !state.data) {
    return (
      <div className="px-4 py-3 text-sm text-red-600">
        The journey could not be loaded.
      </div>
    )
  }

  return (
    <ol className="px-6 py-3 border-l-2 border-indigo-200 dark:border-indigo-900 ml-4 my-2 space-y-2">
      {state.data.events.map((event, index) => (
        <li
          key={index}
          className="text-sm flex flex-wrap items-baseline gap-x-3"
        >
          <span className="font-mono text-xs text-gray-500 dark:text-gray-400">
            {timeOf(event.time)}
          </span>
          {event.pageview ? (
            <span className="text-gray-900 dark:text-gray-100">
              Pageview <span className="font-medium">{event.pathname}</span>
            </span>
          ) : (
            <span className="text-gray-900 dark:text-gray-100">
              Event <span className="font-medium">{event.name}</span>
              {event.pathname ? (
                <span className="text-gray-500"> on {event.pathname}</span>
              ) : null}
            </span>
          )}
          {event.seconds_since_previous !== null &&
            event.seconds_since_previous !== undefined &&
            event.seconds_since_previous > 0 && (
              <span className="text-xs text-gray-400">
                +{formatDuration(event.seconds_since_previous)}
              </span>
            )}
        </li>
      ))}
    </ol>
  )
}

export default function VisitorLog() {
  const site = useSiteContext()
  const { query } = useQueryContext()
  const [sessions, setSessions] = useState([])
  const [page, setPage] = useState(1)
  const [hasMore, setHasMore] = useState(false)
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState(false)
  const [openId, setOpenId] = useState(null)

  // A new period or filter starts the list from the beginning
  useEffect(() => {
    setPage(1)
    setSessions([])
    setOpenId(null)
  }, [query, site])

  useEffect(() => {
    let cancelled = false
    setLoading(true)
    setError(false)
    api
      .get(url.apiPath(site, '/plus-visitors'), query, {
        page,
        limit: PAGE_SIZE
      })
      .then((data) => {
        if (cancelled) return
        setSessions((current) =>
          page === 1 ? data.sessions : [...current, ...data.sessions]
        )
        setHasMore(data.has_more)
        setLoading(false)
      })
      .catch(() => {
        if (cancelled) return
        setError(true)
        setLoading(false)
      })
    return () => {
      cancelled = true
    }
  }, [query, site, page])

  const showDate = query.period !== 'day' && query.period !== 'hour'

  return (
    <div className="w-full mt-6 bg-white rounded-md shadow dark:bg-gray-900">
      <div className="flex items-center justify-between px-4 pt-4 pb-2">
        <h3 className="text-base font-bold dark:text-gray-100">Visitor log</h3>
        <HourBackLink />
      </div>
      <p className="px-4 pb-3 text-xs text-gray-500 dark:text-gray-400">
        Sessions of the selected period, newest first. Visitor IDs rotate daily,
        so the same person on another day appears as another visitor.
      </p>

      {error && (
        <div className="px-4 pb-4 text-sm text-red-600">
          The visitors could not be loaded.
        </div>
      )}

      {!error && !loading && sessions.length === 0 && (
        <div className="px-4 pb-6 text-sm text-gray-500">
          No visitors in this period.
        </div>
      )}

      <ul className="divide-y divide-gray-100 dark:divide-gray-800">
        {sessions.map((s) => (
          <li key={s.session_id}>
            <button
              type="button"
              onClick={() =>
                setOpenId(openId === s.session_id ? null : s.session_id)
              }
              className="w-full text-left px-4 py-2 hover:bg-gray-50 dark:hover:bg-gray-800 flex flex-wrap items-center gap-x-4 gap-y-1"
            >
              <span className="font-mono text-xs text-gray-500 w-28">
                {showDate ? `${dateOf(s.started_at)} ` : ''}
                {timeOf(s.started_at).slice(0, 5)}
              </span>
              <span className="font-medium text-sm dark:text-gray-100">
                {flag(s.country_code)} Visitor #{s.visitor}
              </span>
              <span className="text-sm text-gray-600 dark:text-gray-400">
                {[s.source || 'Direct', s.browser, s.device]
                  .filter(Boolean)
                  .join(' · ')}
              </span>
              <span className="text-sm text-gray-600 dark:text-gray-400 truncate max-w-xs">
                {s.entry_page}
                {s.exit_page && s.exit_page !== s.entry_page
                  ? ` → ${s.exit_page}`
                  : ''}
              </span>
              <span className="ml-auto text-xs text-gray-500">
                {s.events} {s.events === 1 ? 'event' : 'events'} ·{' '}
                {formatDuration(s.duration)}
              </span>
            </button>
            {openId === s.session_id && <Journey sessionId={s.session_id} />}
          </li>
        ))}
      </ul>

      {loading && (
        <div className="px-4 py-3 text-sm text-gray-500">Loading...</div>
      )}

      {hasMore && !loading && (
        <div className="px-4 py-3">
          <button
            type="button"
            onClick={() => setPage((p) => p + 1)}
            className="text-sm font-medium text-indigo-600 hover:text-indigo-800 dark:text-indigo-400"
          >
            Load more
          </button>
        </div>
      )}
    </div>
  )
}
