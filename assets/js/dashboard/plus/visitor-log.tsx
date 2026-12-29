// Plausible Plus: visitor log. One row per visitor of the selected period with the path
// through the site, last seen first. All dashboard filters apply. A click opens the journey.
import React, { useCallback, useEffect, useState } from 'react'
import classNames from 'classnames'
import { ChevronRightIcon, TrophyIcon } from '@heroicons/react/20/solid'
import * as api from '../api'
import * as url from '../util/url'
import * as storage from '../util/storage'
import { useSiteContext } from '../site-context'
import { useQueryContext } from '../query-context'
import { AppNavigationLink } from '../navigation/use-app-navigate'
import { SourceFavicon } from '../stats/sources/source-favicon'
import { browserIconFor } from '../stats/devices'
import { DeviceIcon, OsIcon, VisitorPanel } from './visitor-panel'
import {
  flag,
  formatDuration,
  timeAgo,
  VisitorAvatar,
  visitorIdentity
} from './visitor-identity'

const PAGE_SIZE = 25
const STORAGE_KEY = 'plus_visitor_segment'

type Segment = 'all' | 'engaged' | 'converted'
type Step = { type: 'page' | 'goal'; label: string }

type Visitor = {
  id: string
  last_seen: string
  seconds_ago: number
  online: boolean
  visits: number
  duration: number
  pageviews: number
  converted: boolean
  steps: Step[]
  more_steps: number
  source: string | null
  country_code: string | null
  country: string | null
  city: string | null
  browser: string | null
  os: string | null
  device: string | null
}

type Response = {
  visitors: Visitor[]
  has_more: boolean
  counts: { all: number; engaged: number; converted: number | null } | null
}

const SEGMENTS: { key: Segment; label: string; hint: string }[] = [
  {
    key: 'engaged',
    label: 'Engaged',
    hint: 'At least 2 pages or 30 seconds on the site'
  },
  {
    key: 'converted',
    label: 'Reached a goal',
    hint: 'Triggered an event goal'
  },
  { key: 'all', label: 'Everyone', hint: 'Includes one-page visits and bots' }
]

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

export default function VisitorLog() {
  const site = useSiteContext()
  const { query } = useQueryContext()
  const [segment, setSegment] = useState<Segment>(
    () => (storage.getItem(STORAGE_KEY) as Segment) || 'engaged'
  )
  const [visitors, setVisitors] = useState<Visitor[]>([])
  const [counts, setCounts] = useState<Response['counts']>(null)
  const [page, setPage] = useState(1)
  const [hasMore, setHasMore] = useState(false)
  const [loading, setLoading] = useState(true)
  const [failed, setFailed] = useState(false)
  const [openIndex, setOpenIndex] = useState<number | null>(null)

  const load = useCallback(
    (nextPage: number) =>
      api.get(url.apiPath(site, '/plus-visitors'), query, {
        page: nextPage,
        limit: PAGE_SIZE,
        segment
      }) as Promise<Response>,
    [site, query, segment]
  )

  // a new period, filter or segment starts the list from the beginning
  useEffect(() => {
    let cancelled = false
    setLoading(true)
    setFailed(false)
    setOpenIndex(null)
    load(1)
      .then((data) => {
        if (cancelled) return
        setVisitors(data.visitors)
        setCounts(data.counts)
        setHasMore(data.has_more)
        setPage(1)
        setLoading(false)
      })
      .catch(() => {
        if (cancelled) return
        setFailed(true)
        setLoading(false)
      })
    return () => {
      cancelled = true
    }
  }, [load])

  // Keep the first page fresh while today is shown. Not while somebody reads further down
  // or has a journey open, rows must not move away then.
  useEffect(() => {
    if (page !== 1 || openIndex !== null) return
    let cancelled = false
    const refresh = () =>
      load(1)
        .then((data) => {
          if (cancelled) return
          setVisitors(data.visitors)
          setCounts(data.counts)
          setHasMore(data.has_more)
        })
        .catch(() => {})
    document.addEventListener('tick', refresh)
    return () => {
      cancelled = true
      document.removeEventListener('tick', refresh)
    }
  }, [load, page, openIndex])

  function loadMore() {
    setLoading(true)
    load(page + 1)
      .then((data) => {
        // somebody new may have moved the list since the last page
        setVisitors((current) => {
          const known = new Set(current.map((v) => v.id))
          return [...current, ...data.visitors.filter((v) => !known.has(v.id))]
        })
        setHasMore(data.has_more)
        setPage((p) => p + 1)
      })
      .catch(() => setFailed(true))
      .finally(() => setLoading(false))
  }

  function choose(next: Segment) {
    storage.setItem(STORAGE_KEY, next)
    setSegment(next)
  }

  const open = openIndex === null ? null : visitors[openIndex]
  const multipleDays = query.period !== 'day' && query.period !== 'hour'

  return (
    <section className="w-full mt-5 bg-white rounded-md shadow-sm dark:bg-gray-900">
      <div className="flex flex-wrap items-center justify-between gap-x-6 gap-y-3 p-4">
        <h3 className="font-bold dark:text-gray-100">Visitors</h3>
        <div className="flex gap-x-4 text-xs font-medium text-gray-500 dark:text-gray-400">
          {SEGMENTS.filter(
            ({ key }) =>
              key !== 'converted' || (counts && counts.converted !== null)
          ).map(({ key, label, hint }) => (
            <button
              key={key}
              type="button"
              title={hint}
              aria-pressed={segment === key}
              onClick={() => choose(key)}
              className={classNames('whitespace-nowrap', {
                'text-indigo-600 dark:text-indigo-500 font-bold underline decoration-2 decoration-indigo-600 dark:decoration-indigo-500':
                  segment === key,
                'hover:text-indigo-700 dark:hover:text-indigo-400':
                  segment !== key
              })}
            >
              {label}
              {counts && (
                <span className="ml-1 tabular-nums">
                  {(counts[key] ?? 0).toLocaleString('en-US')}
                </span>
              )}
            </button>
          ))}
        </div>
      </div>

      {failed && (
        <p className="px-4 pb-6 text-sm text-red-600 dark:text-red-400">
          The visitors could not be loaded. Reload the page to try again.
        </p>
      )}

      {!failed && !loading && visitors.length === 0 && (
        <div className="px-4 pt-6 pb-12 text-center text-sm text-gray-500 dark:text-gray-400">
          {counts && counts.all > 0 ? (
            <>
              None of the {counts.all.toLocaleString('en-US')} visitors in this
              period{' '}
              {segment === 'converted' ? 'reached a goal' : 'stayed longer'}.{' '}
              <button
                type="button"
                onClick={() => choose('all')}
                className="font-medium text-indigo-600 dark:text-indigo-400"
              >
                Show everyone
              </button>
            </>
          ) : (
            'No visitors in this period.'
          )}
        </div>
      )}

      <ul
        className={classNames('transition-opacity', {
          'opacity-50': loading && page === 1 && visitors.length > 0
        })}
      >
        {visitors.map((visitor, index) => (
          <Row
            key={visitor.id}
            visitor={visitor}
            multipleDays={multipleDays}
            onOpen={() => setOpenIndex(index)}
          />
        ))}
      </ul>

      {loading && visitors.length === 0 && (
        <div className="h-64 flex items-center justify-center">
          <div className="loading">
            <div />
          </div>
        </div>
      )}

      {hasMore && (
        <div className="flex justify-center border-t border-gray-100 dark:border-gray-800 p-3">
          <button
            type="button"
            disabled={loading}
            onClick={loadMore}
            className="px-3 py-1.5 text-sm font-medium text-indigo-600 hover:text-indigo-800 dark:text-indigo-400 dark:hover:text-indigo-300 disabled:opacity-60"
          >
            {loading ? 'Loading…' : 'Show more'}
          </button>
        </div>
      )}

      {open && openIndex !== null && (
        <VisitorPanel
          domain={site.domain}
          id={open.id}
          countryCode={open.country_code}
          date={open.last_seen.slice(0, 10)}
          onClose={() => setOpenIndex(null)}
          onPrevious={
            openIndex > 0 ? () => setOpenIndex(openIndex - 1) : undefined
          }
          onNext={
            openIndex < visitors.length - 1
              ? () => setOpenIndex(openIndex + 1)
              : undefined
          }
        />
      )}
    </section>
  )
}

function Row({
  visitor,
  multipleDays,
  onOpen
}: {
  visitor: Visitor
  multipleDays: boolean
  onOpen: () => void
}) {
  const { name } = visitorIdentity(visitor.id, visitor.country_code)
  const place = visitor.city || visitor.country

  return (
    <li className="border-t border-gray-100 dark:border-gray-800">
      <button
        type="button"
        onClick={onOpen}
        className="group w-full text-left px-4 py-3 grid grid-cols-[auto_minmax(0,1fr)_auto] md:grid-cols-[auto_13rem_minmax(0,1fr)_7rem_auto] items-center gap-x-3 md:gap-x-4 gap-y-2 text-sm hover:bg-gray-50 dark:hover:bg-gray-850"
      >
        <VisitorAvatar
          id={visitor.id}
          countryCode={visitor.country_code}
          online={visitor.online}
        />

        <span className="min-w-0">
          <span className="block truncate font-medium text-gray-900 dark:text-gray-100">
            {name}
          </span>
          <span className="flex items-center gap-x-1.5 text-gray-500 dark:text-gray-400 [&_img]:mr-0 [&_img]:size-3.5 [&_img]:shrink-0">
            {place && (
              <span className="truncate" title={visitor.country || undefined}>
                {flag(visitor.country_code)} {place}
              </span>
            )}
            <span
              className="flex items-center gap-x-1.5 shrink-0"
              title={[visitor.device, visitor.os, visitor.browser]
                .filter(Boolean)
                .join(', ')}
            >
              {visitor.device && <DeviceIcon device={visitor.device} />}
              {visitor.os && <OsIcon os={visitor.os} />}
              {visitor.browser && browserIconFor(visitor.browser)}
            </span>
          </span>
        </span>

        <span className="col-span-3 row-start-2 md:col-span-1 md:row-start-auto min-w-0">
          <Trail visitor={visitor} />
        </span>

        <span className="col-start-3 row-start-1 md:col-start-auto md:row-start-auto text-right whitespace-nowrap">
          <span className="block text-gray-900 dark:text-gray-100">
            {visitor.online
              ? 'Online now'
              : visitor.seconds_ago < 12 * 3600
                ? timeAgo(visitor.seconds_ago)
                : `${multipleDays ? `${shortDate(visitor.last_seen)}, ` : ''}${visitor.last_seen.slice(11, 16)}`}
          </span>
          <span className="block text-gray-500 dark:text-gray-400 tabular-nums">
            {formatDuration(visitor.duration)}
            {visitor.visits > 1 ? `, ${visitor.visits} visits` : ''}
          </span>
        </span>

        <ChevronRightIcon className="hidden md:block size-4 text-gray-300 group-hover:text-gray-500 dark:text-gray-600 dark:group-hover:text-gray-400" />
      </button>
    </li>
  )
}

const shortDate = (iso: string) =>
  new Date(iso).toLocaleDateString('en-GB', { day: 'numeric', month: 'short' })

// "/free-tools/twitter-video-downloader" becomes "…/twitter-video-downloader": the end of a
// long path says more than its start
function shortPath(path: string) {
  if (path.length <= 28) return path
  const last = path.replace(/\/$/, '').split('/').pop()
  return last && last.length + 2 < path.length ? `…/${last}` : path
}

// Source, pages and goals in one line, e.g. "Google › / › /pricing › Signup"
function Trail({ visitor }: { visitor: Visitor }) {
  const gapAfter = visitor.more_steps > 0 ? 2 : -1

  return (
    <span className="flex flex-wrap items-center gap-x-1.5 gap-y-1 text-gray-600 dark:text-gray-300">
      <span className="inline-flex items-center gap-x-1.5 min-w-0">
        <SourceFavicon
          name={visitor.source || 'Direct / None'}
          className="size-4 shrink-0"
        />
        <span className="truncate max-w-40">{visitor.source || 'Direct'}</span>
      </span>
      {visitor.steps.map((step, i) => (
        <React.Fragment key={i}>
          {i === gapAfter && (
            <TrailItem>
              <span className="text-gray-400 dark:text-gray-500">
                {visitor.more_steps} more
              </span>
            </TrailItem>
          )}
          <TrailItem>
            {step.type === 'goal' ? (
              <span className="inline-flex items-center gap-x-1 rounded-full px-2 py-0.5 text-xs font-medium bg-green-100 text-green-800 dark:bg-green-500/15 dark:text-green-400">
                <TrophyIcon className="size-3" />
                {step.label}
              </span>
            ) : (
              <span
                className="truncate max-w-52 text-gray-900 dark:text-gray-100"
                title={step.label}
              >
                {shortPath(step.label)}
              </span>
            )}
          </TrailItem>
        </React.Fragment>
      ))}
    </span>
  )
}

// the separator stays with the step that follows, so no line ends with one
const TrailItem = ({ children }: { children: React.ReactNode }) => (
  <span className="inline-flex items-center gap-x-1.5 min-w-0">
    <span aria-hidden="true" className="text-gray-300 dark:text-gray-600">
      ›
    </span>
    {children}
  </span>
)
