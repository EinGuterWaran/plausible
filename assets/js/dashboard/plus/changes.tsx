// Plausible Plus: "What you shipped". GitHub commits next to what happened afterwards.
//
// To keep it calm: one entry per day instead of one per commit, maintenance commits only on
// request, quiet dots in the graph that get a color when the numbers clearly moved, and one
// sentence per change instead of a table. Details are one click away.
import React, { useEffect, useState } from 'react'
import classNames from 'classnames'
import { useQuery } from '@tanstack/react-query'
import {
  ArrowDownIcon,
  ArrowUpIcon,
  ChevronRightIcon,
  SparklesIcon,
  XMarkIcon
} from '@heroicons/react/20/solid'
import * as api from '../api'
import * as storage from '../util/storage'
import { apiPath } from '../util/url'
import { PlausibleSite, useSiteContext } from '../site-context'
import { useQueryContext } from '../query-context'
import { SourceFavicon } from '../stats/sources/source-favicon'
import { bucketIndex } from './annotations'
import { SidePanel } from './side-panel'

type Verdict =
  | 'up'
  | 'down'
  | 'new'
  | 'flat'
  | 'with_site'
  | 'trend'
  | 'mix'
  | 'shared'
  | 'early'
  | 'too_early'
  | 'low_traffic'
  | 'no_history'

export type Effect = {
  /** "site" or a page path */
  scope: string
  metric: 'visitors' | 'bounce_rate' | 'conversion_rate'
  before: number
  after: number
  change: number | null
  verdict: Verdict
  good: boolean
  /** full days since the change that were compared */
  days: number
  shared_with: string | null
  /** a rate compared on the same landing pages instead of the whole site */
  same_pages: boolean
}

type Commit = {
  sha: string
  title: string
  author: string | null
  time: string
  pages: string[]
  repo: string
  url: string
}

export type Change = {
  /** first day of a release over several days, `date` is the last one */
  from: string
  date: string
  title: string
  pages: string[]
  site_wide: boolean
  nearby: number
  effects: Effect[]
  headline: Effect | null
  commits: Commit[]
  quiet: Commit[]
}

type ChangesResponse = {
  connected: boolean
  can_connect: boolean
  syncing: boolean
  errors: string[]
  repos: string[]
  from: string
  to: string
  quiet: number
  changes: Change[]
}

type Shift = { name: string; before: number; after: number; diff: number }

type ChangeDetails = Change & {
  today: string
  series: {
    dates: string[]
    site: number[]
    pages: { page: string; values: number[] }[]
  }
  sources: Shift[]
  top_pages: Shift[]
}

const CLEAR: Verdict[] = ['up', 'down', 'new']
const isClear = (effect: Effect | null) =>
  !!effect && CLEAR.includes(effect.verdict)

const settingsPath = (site: PlausibleSite) =>
  `/${encodeURIComponent(site.domain)}/settings/integrations#github`

export function formatDay(date: string, long = false) {
  return new Date(`${date}T00:00:00`).toLocaleDateString('en-GB', {
    weekday: 'short',
    day: 'numeric',
    month: 'short',
    ...(long ? { year: 'numeric' } : {})
  })
}

const formatDays = ({ from, date }: Pick<Change, 'from' | 'date'>) =>
  from === date ? formatDay(date) : formatRange(from, date)

// ---------- data ----------

/** Graph and card share one request. */
export function useChanges() {
  const site = useSiteContext()
  const { query } = useQueryContext()
  const available =
    !site.embedded &&
    !site.shared &&
    !site.isConsolidatedView &&
    query.period !== 'realtime'

  const { data } = useQuery({
    queryKey: ['plus-changes', site.domain, query],
    enabled: available,
    retry: false,
    staleTime: 60_000,
    placeholderData: (previous) => previous,
    // the first sync takes a moment
    refetchInterval: (q) =>
      (q.state.data as ChangesResponse | undefined)?.syncing ? 4000 : false,
    queryFn: (): Promise<ChangesResponse> =>
      api.get(apiPath(site, '/plus-changes'), query)
  })

  return available ? data : undefined
}

const MARKERS_KEY = 'plus_changes_in_graph'
const MARKERS_EVENT = 'plus-changes-toggle'
const markersOn = () => storage.getItem(MARKERS_KEY) !== 'false'

function useMarkersOn() {
  const [on, setOn] = useState(markersOn)
  useEffect(() => {
    const update = () => setOn(markersOn())
    window.addEventListener(MARKERS_EVENT, update)
    return () => window.removeEventListener(MARKERS_EVENT, update)
  }, [])
  return on
}

// ---------- wording ----------

const round = (n: number) =>
  n >= 10 ? Math.round(n).toLocaleString('en-US') : String(+n.toFixed(1))

const METRICS = {
  visitors: 'Visitors',
  bounce_rate: 'Bounce rate',
  conversion_rate: 'Conversion rate'
}

const where = (effect: Effect) =>
  effect.scope === 'site'
    ? 'on the whole site'
    : `on ${prettyPath(effect.scope)}`

export const prettyPath = (path: string) => path.replace(/\*\*/g, '…')

/** One plain sentence per effect. */
function sentence(effect: Effect | null): string {
  if (!effect) return 'Not enough data to compare'
  const change = Math.abs(effect.change ?? 0)
  switch (effect.verdict) {
    case 'up':
    case 'down':
      if (effect.metric !== 'visitors') {
        const name =
          effect.metric === 'bounce_rate' ? 'Bounce rate' : 'Conversion rate'
        return `${name} ${effect.verdict} from ${effectValue(effect, effect.before)} to ${effectValue(effect, effect.after)}${effect.same_pages ? ' on the same landing pages' : ''}`
      }
      return `${change}% ${effect.verdict === 'up' ? 'more' : 'fewer'} visitors ${where(effect)}`
    case 'new':
      return `New page, ${round(effect.after)} visitors a day ${where(effect)}`
    case 'early':
      return `Too early to tell, ${effect.days} of 7 days`
    case 'too_early':
      return effect.days === 0
        ? 'Just shipped'
        : `Too early to tell, ${effect.days} of 7 days`
    case 'shared':
      return `Moved too, but ${formatDay(effect.shared_with!)} explains it better`
    case 'with_site':
      return 'Moved only with the rest of the site'
    case 'trend':
      return `${METRICS[effect.metric]} already ${(effect.change ?? 0) < 0 ? 'falling' : 'rising'} before this change`
    case 'mix':
      return 'Visitors landed on other pages, the same pages did not change'
    case 'low_traffic':
      return 'Too few visitors to compare'
    case 'no_history':
      return 'Too few days of data before the change'
    default:
      return 'No clear change'
  }
}

function EffectText({ effect }: { effect: Effect | null }) {
  const clear = isClear(effect)
  const Icon =
    effect?.verdict === 'new'
      ? SparklesIcon
      : effect?.verdict === 'down'
        ? ArrowDownIcon
        : ArrowUpIcon

  return (
    <span
      className={classNames('inline-flex items-start gap-x-1.5', {
        'text-gray-500 dark:text-gray-400': !clear,
        'font-medium text-green-700 dark:text-green-400': clear && effect?.good,
        'font-medium text-red-600 dark:text-red-400': clear && !effect?.good
      })}
    >
      {clear && <Icon className="size-[1.1em] mt-[0.2em] shrink-0" />}
      <span className="min-w-0 break-words">{sentence(effect)}</span>
    </span>
  )
}

// ---------- in the graph ----------

/** Toolbar button: shows or hides the dots, or leads to the settings. */
export function ChangesButton() {
  const site = useSiteContext()
  const data = useChanges()
  const on = useMarkersOn()

  if (!data || (!data.connected && !data.can_connect)) return null

  const className =
    'flex items-center hover:text-indigo-600 dark:hover:text-indigo-500'

  if (!data.connected) {
    return (
      <a
        href={settingsPath(site)}
        title="Connect GitHub to see what you shipped"
        aria-label="Connect GitHub"
        className={classNames(className, 'text-gray-700 dark:text-gray-300')}
      >
        <CommitIcon className="size-4" />
      </a>
    )
  }

  const label = on ? 'Hide what you shipped' : 'Show what you shipped'
  return (
    <button
      type="button"
      title={label}
      aria-label={label}
      aria-pressed={on}
      onClick={() => {
        storage.setItem(MARKERS_KEY, String(!on))
        window.dispatchEvent(new Event(MARKERS_EVENT))
      }}
      className={classNames(
        className,
        on
          ? 'text-gray-700 dark:text-gray-300'
          : 'text-gray-400 dark:text-gray-600'
      )}
    >
      <CommitIcon className="size-4" />
    </button>
  )
}

// eslint-disable-next-line @typescript-eslint/no-explicit-any
type ChartLike = any

/** Dots on the time axis: gray, or green/red when the numbers clearly moved. */
export function ChangeLayer({
  chart,
  version,
  labels,
  interval
}: {
  chart: ChartLike
  version: number
  labels: string[]
  interval: string
}) {
  const data = useChanges()
  const on = useMarkersOn()
  const [hovered, setHovered] = useState<number | null>(null)
  const [opened, setOpened] = useState<string | null>(null)

  const area = chart?.chartArea
  const visible = on && area && chart.scales?.x && labels?.length > 0

  const buckets = new Map<number, Change[]>()
  if (visible) {
    for (const change of data?.changes ?? []) {
      const index = indexOf(change, labels, interval)
      if (index !== null) {
        buckets.set(index, [...(buckets.get(index) || []), change])
      }
    }
  }

  return (
    <div data-version={version}>
      {Array.from(buckets.entries()).map(([index, changes]) => {
        const x = chart.scales.x.getPixelForValue(index)
        const clear = changes.find((c) => isClear(c.headline))?.headline
        return (
          <div
            key={index}
            className={classNames(
              'absolute -translate-x-1/2 -translate-y-1/2',
              hovered === index ? 'z-20' : 'z-10'
            )}
            style={{
              left: chart.canvas.offsetLeft + x,
              top: chart.canvas.offsetTop + area.bottom
            }}
            onMouseEnter={() => setHovered(index)}
            onMouseLeave={() => setHovered(null)}
          >
            <button
              type="button"
              aria-label={`Shipped: ${changes.map((c) => c.title).join(', ')}`}
              onFocus={() => setHovered(index)}
              onBlur={() => setHovered(null)}
              onClick={() => {
                setHovered(null)
                setOpened(changes[0].date)
              }}
              className="group flex items-center justify-center size-6 cursor-pointer"
            >
              <span
                className={classNames(
                  'rounded-full ring-2 ring-white dark:ring-gray-900 transition-transform group-hover:scale-125',
                  clear
                    ? clear.good
                      ? 'size-3 bg-green-500'
                      : 'size-3 bg-red-500'
                    : 'size-2 bg-gray-400 dark:bg-gray-500'
                )}
              />
            </button>
            {hovered === index && (
              <div
                className={classNames(
                  'absolute bottom-full pb-1 w-72 pointer-events-none',
                  x > (area.left + area.right) / 2 ? 'right-0' : 'left-0'
                )}
              >
                <div className="rounded-md bg-white dark:bg-gray-800 shadow-lg ring-1 ring-black/5 dark:ring-white/10 p-3 flex flex-col gap-y-3 text-sm">
                  {changes.slice(0, 3).map((change) => (
                    <div key={change.date}>
                      <p className="text-gray-500 dark:text-gray-400">
                        {formatDays(change)}
                      </p>
                      <p className="font-medium text-gray-900 dark:text-gray-100 break-words">
                        {change.title}
                        <More count={change.commits.length - 1} />
                      </p>
                      <EffectText effect={change.headline} />
                    </div>
                  ))}
                  {changes.length > 3 && (
                    <p className="text-gray-500 dark:text-gray-400">
                      and {changes.length - 3} more days
                    </p>
                  )}
                </div>
              </div>
            )}
          </div>
        )
      })}
      {opened && <ChangePanel date={opened} onClose={() => setOpened(null)} />}
    </div>
  )
}

function indexOf(change: Change, labels: string[], interval: string) {
  if (interval !== 'hour' && interval !== 'minute') {
    return bucketIndex(labels, interval, change.date)
  }
  // the hour in which the day's main commit went live
  const time = change.commits[0].time.replace('T', ' ')
  const length = interval === 'hour' ? 13 : 16
  const index = labels.findIndex(
    (label) =>
      (label || '').replace('T', ' ').slice(0, length) === time.slice(0, length)
  )
  return index >= 0 ? index : null
}

const More = ({ count }: { count: number }) =>
  count > 0 ? (
    <span className="font-normal text-gray-500 dark:text-gray-400">
      {' '}
      +{count} more
    </span>
  ) : null

// ---------- card ----------

const DISMISSED_KEY = 'plus_changes_hint_dismissed'

export default function ChangesCard() {
  const site = useSiteContext()
  const data = useChanges()
  const [tab, setTab] = useState<'moved' | 'all' | null>(null)
  const [expanded, setExpanded] = useState(false)
  const [opened, setOpened] = useState<string | null>(null)
  const [dismissed, setDismissed] = useState(
    () => storage.getItem(DISMISSED_KEY) === 'true'
  )

  if (!data) return null

  if (!data.connected) {
    if (!data.can_connect || dismissed) return null
    return (
      <section className="mt-5 flex items-center gap-x-4 bg-white dark:bg-gray-900 rounded-md shadow-sm p-4 text-sm">
        <CommitIcon className="size-5 shrink-0 text-gray-400" />
        <p className="flex-1 text-gray-600 dark:text-gray-300">
          Connect GitHub to see which of your changes moved the numbers.
        </p>
        <a
          href={settingsPath(site)}
          className="font-medium text-indigo-600 dark:text-indigo-400"
        >
          Connect
        </a>
        <button
          type="button"
          aria-label="Hide this hint"
          onClick={() => {
            storage.setItem(DISMISSED_KEY, 'true')
            setDismissed(true)
          }}
          className="text-gray-400 hover:text-gray-600 dark:hover:text-gray-200"
        >
          <XMarkIcon className="size-4" />
        </button>
      </section>
    )
  }

  const moved = data.changes.filter((c) => isClear(c.headline))
  const active = tab ?? (moved.length > 0 ? 'moved' : 'all')
  const list = active === 'moved' ? moved : data.changes
  const shown = expanded ? list : list.slice(0, 5)

  return (
    <section className="mt-5 bg-white dark:bg-gray-900 rounded-md shadow-sm">
      <div className="flex flex-wrap items-center justify-between gap-x-6 gap-y-3 p-4">
        <h3 className="font-bold dark:text-gray-100">
          What you shipped
          <span className="ml-2 text-sm font-normal text-gray-500 dark:text-gray-400">
            {formatRange(data.from, data.to)}
          </span>
        </h3>
        {data.changes.length > 0 && (
          <div className="flex gap-x-4 text-xs font-medium text-gray-500 dark:text-gray-400">
            {(
              [
                ['moved', 'Moved the numbers', moved.length],
                ['all', 'All changes', data.changes.length]
              ] as const
            ).map(([key, label, count]) => (
              <button
                key={key}
                type="button"
                aria-pressed={active === key}
                onClick={() => {
                  setTab(key)
                  setExpanded(false)
                }}
                className={classNames('whitespace-nowrap', {
                  'text-indigo-600 dark:text-indigo-500 font-bold underline decoration-2 decoration-indigo-600 dark:decoration-indigo-500':
                    active === key,
                  'hover:text-indigo-700 dark:hover:text-indigo-400':
                    active !== key
                })}
              >
                {label} <span className="tabular-nums">{count}</span>
              </button>
            ))}
          </div>
        )}
      </div>

      {data.errors.map((error) => (
        <p
          key={error}
          className="px-4 pb-3 text-sm text-red-600 dark:text-red-400"
        >
          {error}{' '}
          {data.can_connect && (
            <a href={settingsPath(site)} className="font-medium underline">
              Open settings
            </a>
          )}
        </p>
      ))}

      {list.length === 0 && (
        <p className="px-4 pt-6 pb-12 text-center text-sm text-gray-500 dark:text-gray-400">
          {data.syncing
            ? 'Reading your commits…'
            : active === 'moved'
              ? 'No change clearly moved the numbers yet.'
              : 'Nothing shipped in this period.'}
        </p>
      )}

      <ul>
        {shown.map((change) => (
          <li
            key={change.date}
            className="border-t border-gray-100 dark:border-gray-800"
          >
            <button
              type="button"
              onClick={() => setOpened(change.date)}
              className="group w-full text-left px-4 py-3 grid grid-cols-1 md:grid-cols-[6.5rem_minmax(0,1fr)_minmax(0,20rem)_auto] items-baseline gap-x-4 gap-y-1 text-sm hover:bg-gray-50 dark:hover:bg-gray-850"
            >
              <span className="text-gray-500 dark:text-gray-400">
                {formatDays(change)}
              </span>
              <span className="min-w-0 font-medium text-gray-900 dark:text-gray-100 break-words">
                {change.title}
                <More count={change.commits.length - 1} />
              </span>
              <EffectText effect={change.headline} />
              <ChevronRightIcon className="hidden md:block self-center size-4 text-gray-300 group-hover:text-gray-500 dark:text-gray-600 dark:group-hover:text-gray-400" />
            </button>
          </li>
        ))}
      </ul>

      {(list.length > shown.length || (active === 'all' && data.quiet > 0)) && (
        <div className="flex items-center justify-between border-t border-gray-100 dark:border-gray-800 px-4 py-3 text-sm text-gray-500 dark:text-gray-400">
          <span>
            {active === 'all' && data.quiet > 0
              ? `${data.quiet} maintenance ${data.quiet === 1 ? 'commit' : 'commits'} left out`
              : ''}
          </span>
          {list.length > shown.length && (
            <button
              type="button"
              onClick={() => setExpanded(true)}
              className="font-medium text-indigo-600 dark:text-indigo-400"
            >
              Show all {list.length}
            </button>
          )}
        </div>
      )}

      {opened && (
        <ChangePanel
          date={opened}
          onClose={() => setOpened(null)}
          onPrevious={step(list, opened, -1, setOpened)}
          onNext={step(list, opened, 1, setOpened)}
        />
      )}
    </section>
  )
}

function step(
  list: Change[],
  current: string,
  by: number,
  open: (date: string) => void
) {
  const target = list[list.findIndex((c) => c.date === current) + by]
  return target ? () => open(target.date) : undefined
}

function formatRange(from: string, to: string) {
  const short = (d: string) =>
    new Date(`${d}T00:00:00`).toLocaleDateString('en-GB', {
      day: 'numeric',
      month: 'short'
    })
  return `${short(from)} to ${short(to)}`
}

// ---------- details ----------

function ChangePanel({
  date,
  onClose,
  onPrevious,
  onNext
}: {
  date: string
  onClose: () => void
  onPrevious?: () => void
  onNext?: () => void
}) {
  const site = useSiteContext()
  const { data, isError } = useQuery({
    queryKey: ['plus-change', site.domain, date],
    retry: false,
    queryFn: (): Promise<ChangeDetails> =>
      api.get(apiPath(site, `/plus-changes/${date}`))
  })

  return (
    <SidePanel
      label={`Shipped on ${formatDay(date)}`}
      onClose={onClose}
      onPrevious={onPrevious}
      onNext={onNext}
    >
      <div className="px-6 pt-6 pb-10 text-sm">
        <p className="text-gray-500 dark:text-gray-400">
          {data && data.from !== data.date
            ? formatRange(data.from, data.date)
            : formatDay(date, true)}
        </p>
        {isError && (
          <p className="mt-6 text-red-600 dark:text-red-400">
            This change could not be loaded. Close the panel and try again.
          </p>
        )}
        {!data && !isError && (
          <div className="mt-12 flex justify-center">
            <div className="loading">
              <div />
            </div>
          </div>
        )}
        {data && <Details key={date} change={data} />}
      </div>
    </SidePanel>
  )
}

function Details({ change }: { change: ChangeDetails }) {
  const { series, headline } = change
  const [scope, setScope] = useState(
    headline && series.pages.some((p) => p.page === headline.scope)
      ? headline.scope
      : 'site'
  )
  const values =
    series.pages.find((p) => p.page === scope)?.values ?? series.site

  return (
    <>
      <h2 className="mt-1 pr-10 text-lg font-bold break-words">
        {change.title}
      </h2>
      <p className="mt-2 text-base">
        <EffectText effect={headline} />
      </p>

      <div className="mt-6">
        <div className="flex flex-wrap gap-x-4 gap-y-1 text-xs font-medium text-gray-500 dark:text-gray-400">
          {['site', ...series.pages.map((p) => p.page)].map((key) => (
            <button
              key={key}
              type="button"
              aria-pressed={scope === key}
              onClick={() => setScope(key)}
              className={classNames('break-all text-left', {
                'text-indigo-600 dark:text-indigo-500 font-bold underline decoration-2 decoration-indigo-600 dark:decoration-indigo-500':
                  scope === key
              })}
            >
              {key === 'site' ? 'Whole site' : prettyPath(key)}
            </button>
          ))}
        </div>
        <BeforeAfterChart
          dates={series.dates}
          values={values}
          from={change.from}
          date={change.date}
          today={change.today}
        />
      </div>

      {change.effects.length > 0 && (
        <table className="mt-6 w-full tabular-nums">
          <thead>
            <tr className="text-left text-gray-500 dark:text-gray-400">
              <th className="pb-2 font-normal">Average per day</th>
              <th className="pb-2 pl-4 font-normal text-right">Before</th>
              <th className="pb-2 pl-4 font-normal text-right">After</th>
            </tr>
          </thead>
          <tbody>
            {byRelevance(change.effects).map((effect) => (
              <tr
                key={effect.scope + effect.metric}
                className="align-top border-t border-gray-100 dark:border-gray-800"
              >
                <td className="py-2">
                  <span className="block break-all">
                    {effect.scope === 'site'
                      ? METRICS[effect.metric]
                      : prettyPath(effect.scope)}
                  </span>
                  <span className="block text-xs">
                    <EffectText effect={effect} />
                  </span>
                </td>
                <td className="py-2 pl-4 text-right">
                  {effectValue(effect, effect.before)}
                </td>
                <td className="py-2 pl-4 text-right font-medium">
                  {effect.days === 0 ? '…' : effectValue(effect, effect.after)}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      )}

      {change.nearby > 0 && isClear(headline) && (
        <p className="mt-4 rounded-md bg-gray-50 dark:bg-gray-850 px-3 py-2 text-gray-600 dark:text-gray-300">
          You shipped on {change.nearby} other{' '}
          {change.nearby === 1 ? 'day' : 'days'} in the same week, so part of
          this may come from there.
        </p>
      )}

      <Shifts
        title="Where the difference comes from"
        shifts={change.sources}
        source
      />
      <Shifts title="Pages that moved most" shifts={change.top_pages} />

      <h3 className="mt-8 font-bold">
        {change.commits.length === 1
          ? '1 commit'
          : `${change.commits.length} commits`}
      </h3>
      <Commits commits={change.commits} />

      {change.quiet.length > 0 && (
        <details className="mt-3">
          <summary className="cursor-pointer text-gray-500 dark:text-gray-400">
            {change.quiet.length} maintenance{' '}
            {change.quiet.length === 1 ? 'commit' : 'commits'}
          </summary>
          <Commits commits={change.quiet} />
        </details>
      )}

      <p className="mt-8 text-xs text-gray-500 dark:text-gray-400">
        Compares up to 14 days before with 7 or 14 full days after. A change
        counts only when it is clearly larger than the usual ups and downs.
        Bounce and conversion rate are compared on the same landing pages. That
        makes a cause likely, it does not prove it.
      </p>
    </>
  )
}

// clear effects first, what cannot be compared last
const byRelevance = (effects: Effect[]) => {
  const rank = (e: Effect) =>
    isClear(e) ? 0 : ['low_traffic', 'no_history'].includes(e.verdict) ? 2 : 1
  return [...effects].sort((a, b) => rank(a) - rank(b))
}

const effectValue = (effect: Effect, value: number) =>
  effect.metric === 'visitors' ? round(value) : `${+value.toFixed(1)}%`

function Shifts({
  title,
  shifts,
  source = false
}: {
  title: string
  shifts: Shift[]
  source?: boolean
}) {
  if (shifts.length === 0) return null
  return (
    <>
      <h3 className="mt-8 font-bold">{title}</h3>
      <ul className="mt-2">
        {shifts.map((shift) => (
          <li
            key={shift.name}
            className="flex items-center gap-x-2 py-1.5 tabular-nums"
          >
            {source && (
              <SourceFavicon name={shift.name} className="size-4 shrink-0" />
            )}
            <span className="min-w-0 flex-1 truncate" title={shift.name}>
              {shift.name}
            </span>
            <span className="text-gray-500 dark:text-gray-400 whitespace-nowrap">
              {round(shift.before)} → {round(shift.after)}
            </span>
            <span
              className={classNames(
                'w-20 text-right font-medium whitespace-nowrap',
                shift.diff > 0
                  ? 'text-green-700 dark:text-green-400'
                  : 'text-red-600 dark:text-red-400'
              )}
            >
              {shift.diff > 0 ? '+' : '−'}
              {round(Math.abs(shift.diff))} a day
            </span>
          </li>
        ))}
      </ul>
    </>
  )
}

function Commits({ commits }: { commits: Commit[] }) {
  const repos = new Set(commits.map((c) => c.repo))
  return (
    <ul className="mt-2">
      {commits.map((commit) => (
        <li key={commit.url} className="flex gap-x-3 py-1.5">
          <CommitIcon className="size-4 mt-0.5 shrink-0 text-gray-400" />
          <div className="min-w-0">
            <a
              href={commit.url}
              target="_blank"
              rel="noopener noreferrer"
              className="break-words hover:text-indigo-600 dark:hover:text-indigo-400"
            >
              {commit.title}
            </a>
            <p className="text-gray-500 dark:text-gray-400 break-words">
              {[
                commit.time.slice(11, 16),
                commit.author,
                repos.size > 1 ? commit.repo : null,
                commit.pages.map(prettyPath).join(', ')
              ]
                .filter(Boolean)
                .join(', ')}
            </p>
          </div>
        </li>
      ))}
    </ul>
  )
}

/** Daily visitors, the day of the change and the averages of both sides. */
function BeforeAfterChart({
  dates,
  values,
  from,
  date,
  today
}: {
  dates: string[]
  values: number[]
  from: string
  date: string
  today: string
}) {
  const width = 464
  const height = 150
  const bottom = height - 22
  const top = 12
  const max = Math.max(...values, 1)
  const x = (i: number) =>
    dates.length > 1 ? (i / (dates.length - 1)) * (width - 8) + 4 : width / 2
  const y = (v: number) => bottom - (v / max) * (bottom - top)

  const at = dates.indexOf(date)
  // a release can take several days, they belong to neither side
  const first = dates.indexOf(from)
  // today is not over yet
  const end =
    dates[dates.length - 1] === today ? dates.length - 1 : dates.length
  const mean = (from: number, to: number) => {
    const part = values.slice(from, to)
    return part.length ? part.reduce((a, b) => a + b, 0) / part.length : null
  }
  const before = mean(0, first)
  const after = mean(at + 1, end)
  const points = values
    .slice(0, end)
    .map((v, i) => `${x(i)},${y(v)}`)
    .join(' ')

  return (
    <svg
      viewBox={`0 0 ${width} ${height}`}
      role="img"
      aria-label={`Visitors per day. Average before ${round(before ?? 0)}, after ${round(after ?? 0)}.`}
      className="mt-3 w-full"
    >
      {first < at && (
        <rect
          x={x(first)}
          y={top - 8}
          width={x(at) - x(first)}
          height={bottom - top + 8}
          className="fill-gray-100 dark:fill-gray-800"
        />
      )}
      <line
        x1={x(at)}
        x2={x(at)}
        y1={top - 8}
        y2={bottom}
        className="stroke-gray-400 dark:stroke-gray-500"
        strokeDasharray="3 3"
      />
      <polyline
        points={points}
        fill="none"
        strokeWidth="2"
        strokeLinejoin="round"
        className="stroke-indigo-300 dark:stroke-indigo-400/60"
      />
      {before !== null && first > 1 && (
        <line
          x1={x(0)}
          x2={x(first - 1)}
          y1={y(before)}
          y2={y(before)}
          strokeWidth="2"
          className="stroke-gray-500 dark:stroke-gray-300"
        />
      )}
      {after !== null && end - at > 2 && (
        <line
          x1={x(at + 1)}
          x2={x(end - 1)}
          y1={y(after)}
          y2={y(after)}
          strokeWidth="2"
          className="stroke-gray-900 dark:stroke-white"
        />
      )}
      <circle
        cx={x(at)}
        cy={bottom}
        r="4"
        className="fill-gray-500 dark:fill-gray-300"
      />
      {dates.map((d, i) => (
        <rect
          key={d}
          x={x(i) - width / dates.length / 2}
          y={0}
          width={width / dates.length}
          height={bottom}
          fill="transparent"
        >
          <title>{`${formatDay(d)}: ${values[i].toLocaleString('en-US')} visitors${d === today ? ' so far' : ''}`}</title>
        </rect>
      ))}
      <g className="fill-gray-500 dark:fill-gray-400" fontSize="11">
        <text x="4" y={height - 4}>
          {formatDay(dates[0])}
        </text>
        {at > 3 && at < dates.length - 4 && (
          <text x={x(at)} y={height - 4} textAnchor="middle">
            shipped
          </text>
        )}
        <text x={width - 4} y={height - 4} textAnchor="end">
          {formatDay(dates[dates.length - 1])}
        </text>
      </g>
    </svg>
  )
}

function CommitIcon({ className }: { className?: string }) {
  return (
    <svg
      className={className}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="2"
      strokeLinecap="round"
      aria-hidden="true"
    >
      <circle cx="12" cy="12" r="4" />
      <path d="M2 12h6M16 12h6" />
    </svg>
  )
}
