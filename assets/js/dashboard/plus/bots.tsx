// Plausible Plus: switch in the graph toolbar that hides obvious bots from all numbers.
// The switch is saved for the site, so everybody sees the same numbers.
import React, { useEffect, useRef, useState } from 'react'
import classNames from 'classnames'
import { useQuery } from '@tanstack/react-query'
import * as api from '../api'
import { apiPath } from '../util/url'
import { useSiteContext } from '../site-context'
import { useQueryContext } from '../query-context'

type BotsResponse = {
  enabled: boolean
  can_edit: boolean
  can_edit_all: boolean
  imported: boolean
  visitors: number
  bots: number
}

const number = (n: number) => n.toLocaleString('en-US')

/** Below this share the toolbar does not mention bots while they are shown. */
const WORTH_MENTIONING = 0.05

export function BotsButton() {
  const site = useSiteContext()
  const { query } = useQueryContext()
  const [open, setOpen] = useState(false)
  const [saving, setSaving] = useState(false)
  const [failed, setFailed] = useState(false)
  const root = useRef<HTMLDivElement>(null)
  const available =
    !site.embedded &&
    !site.shared &&
    !site.isConsolidatedView &&
    query.period !== 'realtime'

  const { data } = useQuery({
    queryKey: ['plus-bots', site.domain, query],
    enabled: available,
    retry: false,
    placeholderData: (previous) => previous,
    queryFn: (): Promise<BotsResponse> =>
      api.get(apiPath(site, '/plus-bots'), query)
  })

  useEffect(() => {
    if (!open) return
    const onPointer = (event: PointerEvent) => {
      if (!root.current?.contains(event.target as Node)) setOpen(false)
    }
    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        // Escape would also clear the filters of the dashboard
        event.stopPropagation()
        setOpen(false)
      }
    }
    document.addEventListener('pointerdown', onPointer)
    window.addEventListener('keydown', onKey, true)
    return () => {
      document.removeEventListener('pointerdown', onPointer)
      window.removeEventListener('keydown', onKey, true)
    }
  }, [open])

  if (!available || !data) return null

  const { enabled, bots, visitors } = data
  const share = visitors > 0 ? bots / visitors : 0

  async function save(body: { enabled: boolean; all_sites: boolean }) {
    setSaving(true)
    setFailed(false)
    try {
      await api.mutation(apiPath(site, '/plus-bots').replace(/\/$/, ''), {
        method: 'PUT',
        body
      })
      // every number on the page changes
      window.location.reload()
    } catch {
      setSaving(false)
      setFailed(true)
    }
  }

  const text = enabled
    ? bots > 0
      ? `${number(bots)} bots hidden`
      : null
    : share >= WORTH_MENTIONING
      ? `${number(bots)} likely bots`
      : null

  return (
    <div ref={root} className="relative flex items-center">
      <button
        type="button"
        aria-expanded={open}
        aria-label={text ?? (enabled ? 'Bots are hidden' : 'Hide bots')}
        title={enabled ? 'Bots are hidden' : 'Hide bots'}
        onClick={() => setOpen(!open)}
        className={classNames(
          'flex items-center gap-x-1.5 text-xs font-medium hover:text-indigo-600 dark:hover:text-indigo-500',
          enabled
            ? 'text-indigo-600 dark:text-indigo-500'
            : 'text-gray-700 dark:text-gray-300'
        )}
      >
        <RobotIcon className="size-4" />
        {text && <span className="hidden sm:inline">{text}</span>}
      </button>

      {open && (
        <div
          role="dialog"
          aria-label="Bots"
          className="absolute right-0 top-full mt-2 z-30 w-72 rounded-md bg-white dark:bg-gray-800 shadow-lg ring-1 ring-black/5 dark:ring-white/10 p-4 text-sm text-gray-600 dark:text-gray-300"
        >
          <label className="flex items-center justify-between gap-x-4 font-bold text-gray-900 dark:text-gray-100">
            Hide obvious bots
            <input
              type="checkbox"
              role="switch"
              checked={enabled}
              disabled={saving || !data.can_edit}
              onChange={() => save({ enabled: !enabled, all_sites: false })}
              className="peer sr-only"
            />
            <span
              aria-hidden="true"
              className={classNames(
                'relative shrink-0 w-9 h-5 rounded-full transition-colors peer-focus-visible:ring-2 peer-focus-visible:ring-indigo-500 peer-focus-visible:ring-offset-2 dark:ring-offset-gray-800',
                enabled ? 'bg-indigo-600' : 'bg-gray-300 dark:bg-gray-600',
                saving || !data.can_edit
                  ? 'opacity-60 cursor-not-allowed'
                  : 'cursor-pointer'
              )}
            >
              <span
                className={classNames(
                  'absolute left-0.5 top-0.5 size-4 rounded-full bg-white transition-transform',
                  { 'translate-x-4': enabled }
                )}
              />
            </span>
          </label>
          <p className="mt-3">
            {number(bots)} of {number(visitors)} visitors in this period look
            like bots
            {bots > 0 && ` (${Math.max(1, Math.round(share * 100))}%)`}.
          </p>
          <p className="mt-2">
            They come without a source, open one page and then never send
            anything again. Nothing is deleted, you can switch this off at any
            time.
          </p>
          {data.imported && (
            <p className="mt-2">
              Imported data cannot be filtered, so comparisons with that time
              look worse than they are.
            </p>
          )}
          {data.can_edit_all && enabled && (
            <button
              type="button"
              disabled={saving}
              onClick={() => save({ enabled: true, all_sites: true })}
              className="mt-3 font-medium text-indigo-600 dark:text-indigo-400 disabled:opacity-60"
            >
              Hide bots on all sites of the team
            </button>
          )}
          {!data.can_edit && (
            <p className="mt-2">Editors of this site can change this.</p>
          )}
          {failed && (
            <p role="alert" className="mt-2 text-red-600 dark:text-red-400">
              This could not be saved. Please try again.
            </p>
          )}
        </div>
      )}
    </div>
  )
}

function RobotIcon({ className }: { className?: string }) {
  return (
    <svg
      className={className}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="2"
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
    >
      <path d="M12 7V3M5 7h14a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V9a2 2 0 0 1 2-2Z" />
      <path d="M9 12v2M15 12v2" />
    </svg>
  )
}
