// Plausible Plus: everything one visitor did, visit by visit.
import React, { useEffect, useState } from 'react'
import classNames from 'classnames'
import {
  CursorArrowRaysIcon,
  DocumentTextIcon,
  TrophyIcon
} from '@heroicons/react/20/solid'
import * as api from '../api'
import { apiPath } from '../util/url'
import { SourceFavicon } from '../stats/sources/source-favicon'
import { browserIconFor, osIconFor, screenSizeIconFor } from '../stats/devices'
import { SidePanel } from './side-panel'
import {
  flag,
  formatDuration,
  VisitorAvatar,
  visitorIdentity
} from './visitor-identity'

type JourneyEvent = {
  time: string
  type: 'page' | 'goal' | 'event'
  name: string
  pathname: string
  seconds: number | null
  scroll_depth: number | null
  props: { key: string; value: string }[]
}

type Journey = {
  id: string
  first_seen: string
  last_seen: string
  online: boolean
  pageviews: number
  country_code: string | null
  country: string | null
  city: string | null
  browser: string | null
  browser_name: string | null
  os: string | null
  os_name: string | null
  device: string | null
  visits: {
    started_at: string
    duration: number
    source: string | null
    referrer: string | null
    campaign: string | null
    events: JourneyEvent[]
  }[]
}

const clock = (iso: string) => iso.slice(11, 16)

const day = (iso: string) =>
  new Date(iso).toLocaleDateString('en-GB', {
    weekday: 'short',
    day: 'numeric',
    month: 'short'
  })

export function VisitorPanel({
  domain,
  id,
  countryCode,
  date,
  onClose,
  onPrevious,
  onNext
}: {
  /** the site the visitor was on, in "All sites" one of its sites */
  domain: string
  id: string
  /** as in the list, so that the name stays the same */
  countryCode: string | null
  date: string
  onClose: () => void
  onPrevious?: () => void
  onNext?: () => void
}) {
  const [journey, setJourney] = useState<Journey | null>(null)
  const [failed, setFailed] = useState(false)
  const { name } = visitorIdentity(id, countryCode)

  useEffect(() => {
    let cancelled = false
    setJourney(null)
    setFailed(false)
    fetchJourney(domain, id, date)
      .then((data) => !cancelled && setJourney(data))
      .catch(() => !cancelled && setFailed(true))
    return () => {
      cancelled = true
    }
  }, [domain, id, date])

  return (
    <SidePanel
      label={`Journey of ${name}`}
      onClose={onClose}
      onPrevious={onPrevious}
      onNext={onNext}
    >
      <div className="px-6 pt-6 pb-10">
        <div className="flex items-center gap-x-4 pr-10">
          <VisitorAvatar
            id={id}
            countryCode={countryCode}
            online={journey?.online}
            size="lg"
          />
          <div className="min-w-0">
            <h2 className="text-lg font-bold">{name}</h2>
            {journey && (
              <p className="text-sm text-gray-500 dark:text-gray-400">
                {journey.online
                  ? 'Online now'
                  : `Last seen ${day(journey.last_seen)}, ${clock(journey.last_seen)}`}
              </p>
            )}
          </div>
        </div>

        {failed && (
          <p className="mt-6 text-sm text-red-600 dark:text-red-400">
            This journey could not be loaded. Close the panel and try again.
          </p>
        )}
        {!journey && !failed && (
          <div className="mt-12 flex justify-center">
            <div className="loading">
              <div />
            </div>
          </div>
        )}

        {journey && (
          <>
            <ul className="mt-5 flex flex-wrap gap-x-5 gap-y-2 text-sm">
              {journey.country && (
                <Fact icon={<span>{flag(journey.country_code)}</span>}>
                  {[journey.city, journey.country].filter(Boolean).join(', ')}
                </Fact>
              )}
              {journey.device && (
                <Fact icon={<DeviceIcon device={journey.device} />}>
                  {journey.device}
                </Fact>
              )}
              {journey.os && (
                <Fact icon={<OsIcon os={journey.os_name!} />}>
                  {journey.os}
                </Fact>
              )}
              {journey.browser && (
                <Fact icon={browserIconFor(journey.browser_name)}>
                  {journey.browser}
                </Fact>
              )}
            </ul>

            <p className="mt-3 text-xs text-gray-500 dark:text-gray-400">
              Name and face are made up.
            </p>

            {journey.visits.map((visit, i) => (
              <section key={i} className="mt-8">
                <div className="flex items-baseline justify-between gap-x-4 border-b border-gray-200 dark:border-gray-700 pb-2">
                  <h3 className="text-sm font-bold">
                    {journey.visits.length > 1
                      ? `Visit ${i + 1}, ${clock(visit.started_at)}`
                      : `${day(visit.started_at)}, ${clock(visit.started_at)}`}
                  </h3>
                  <span className="text-sm text-gray-500 dark:text-gray-400 tabular-nums">
                    {formatDuration(visit.duration)}
                  </span>
                </div>
                <p className="mt-3 flex items-center gap-x-2 text-sm text-gray-600 dark:text-gray-300 min-w-0">
                  <SourceFavicon
                    name={visit.source || 'Direct / None'}
                    className="size-4 shrink-0"
                  />
                  <span
                    className="truncate"
                    title={visit.referrer || undefined}
                  >
                    {visit.source
                      ? `Came from ${visit.source}`
                      : 'Came directly'}
                    {visit.campaign ? ` (${visit.campaign})` : ''}
                  </span>
                </p>
                <ol className="mt-3">
                  {visit.events.map((event, j) => (
                    <Step
                      key={j}
                      event={event}
                      last={j === visit.events.length - 1}
                    />
                  ))}
                </ol>
              </section>
            ))}
          </>
        )}
      </div>
    </SidePanel>
  )
}

function fetchJourney(domain: string, id: string, date: string) {
  return api.get(
    apiPath({ domain }, `/plus-visitors/${id}`).replace(/\/$/, '') +
      `?date=${date}`
  ) as Promise<Journey>
}

function Fact({
  icon,
  children
}: {
  icon: React.ReactNode
  children: React.ReactNode
}) {
  return (
    <li className="flex items-center gap-x-1.5 [&_img]:mr-0">
      {icon}
      {children}
    </li>
  )
}

export function DeviceIcon({ device }: { device: string }) {
  return (
    <span className="inline-flex size-4 text-gray-500 dark:text-gray-400 [&_svg]:size-4 [&_svg]:mt-0 [&>span]:flex [&>span]:mr-0">
      {screenSizeIconFor(device)}
    </span>
  )
}

/** The Apple logo is black and would disappear on a dark background. */
export const OsIcon = ({ os }: { os: string }) => (
  <span className={classNames('shrink-0', { 'dark:invert': os === 'Mac' })}>
    {osIconFor(os)}
  </span>
)

function Step({ event, last }: { event: JourneyEvent; last: boolean }) {
  const Icon = {
    page: DocumentTextIcon,
    goal: TrophyIcon,
    event: CursorArrowRaysIcon
  }[event.type]

  const details = [
    event.seconds ? `${formatDuration(event.seconds)} on page` : null,
    event.scroll_depth ? `scrolled ${event.scroll_depth}%` : null
  ].filter(Boolean)

  return (
    <li className="relative flex gap-x-3 pb-4 text-sm">
      {!last && (
        <span className="absolute left-3 top-7 bottom-0 -ml-px w-0.5 bg-gray-200 dark:bg-gray-700" />
      )}
      <span
        className={classNames(
          'relative shrink-0 flex items-center justify-center size-6 rounded-full',
          event.type === 'goal'
            ? 'bg-green-100 text-green-700 dark:bg-green-500/20 dark:text-green-400'
            : 'bg-gray-100 text-gray-500 dark:bg-gray-800 dark:text-gray-400'
        )}
      >
        <Icon className="size-3.5" />
      </span>
      <div className="min-w-0 flex-1 pt-0.5">
        <p
          className={classNames('break-words', {
            'font-medium': event.type !== 'event'
          })}
        >
          {event.type === 'page' ? event.pathname : event.name}
        </p>
        {details.length > 0 && (
          <p className="text-gray-500 dark:text-gray-400">
            {details.join(', ')}
          </p>
        )}
        {event.props.length > 0 && (
          <dl className="mt-1 grid grid-cols-[auto_1fr] gap-x-3 text-gray-500 dark:text-gray-400">
            {event.props.map((prop) => (
              <React.Fragment key={prop.key}>
                <dt>{prop.key}</dt>
                <dd className="break-all text-gray-700 dark:text-gray-300">
                  {prop.value}
                </dd>
              </React.Fragment>
            ))}
          </dl>
        )}
      </div>
      <time className="shrink-0 pt-0.5 text-gray-500 dark:text-gray-400 tabular-nums">
        {clock(event.time)}
      </time>
    </li>
  )
}
