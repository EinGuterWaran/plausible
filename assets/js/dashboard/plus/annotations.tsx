// Plausible Plus: annotations (notes on a date) in the main graph.
import React, { useCallback, useEffect, useRef, useState } from 'react'
import * as api from '../api'
import { PlausibleSite } from '../site-context'

export type Annotation = {
  id: number
  date: string
  text: string
  author: string | null
  site: string | null
}

type AnnotationsState = {
  annotations: Annotation[]
  canEdit: boolean
  reload: () => void
}

const basePath = (site: PlausibleSite) =>
  `/api/${encodeURIComponent(site.domain)}/plus-annotations`

export function useAnnotations(site: PlausibleSite): AnnotationsState {
  const [annotations, setAnnotations] = useState<Annotation[]>([])
  const [canEdit, setCanEdit] = useState(false)

  const reload = useCallback(() => {
    api
      .get(basePath(site))
      .then((res: { annotations: Annotation[]; can_edit: boolean }) => {
        setAnnotations(res.annotations || [])
        setCanEdit(!!res.can_edit)
      })
      .catch(() => {
        setAnnotations([])
        setCanEdit(false)
      })
  }, [site])

  useEffect(() => {
    reload()
  }, [reload])

  return { annotations, canEdit, reload }
}

function saveAnnotation(
  site: PlausibleSite,
  values: { id?: number; date: string; text: string }
) {
  const body = { date: values.date, text: values.text }
  return values.id
    ? api.mutation(`${basePath(site)}/${values.id}`, { method: 'PATCH', body })
    : api.mutation(basePath(site), { method: 'POST', body })
}

function deleteAnnotation(site: PlausibleSite, id: number) {
  return api.mutation(`${basePath(site)}/${id}`, { method: 'DELETE' })
}

// ---------- placing notes on the graph ----------

const DAY_MS = 24 * 60 * 60 * 1000

export function bucketIndex(
  labels: string[],
  interval: string,
  date: string
): number | null {
  const day = (label: string) => (label || '').slice(0, 10)

  if (interval === 'day') {
    const i = labels.findIndex((l) => day(l) === date)
    return i >= 0 ? i : null
  }

  if (interval === 'hour' || interval === 'minute') {
    const i = labels.findIndex((l) => day(l) === date)
    return i >= 0 ? i : null
  }

  if (interval === 'month') {
    const i = labels.findIndex((l) => day(l).slice(0, 7) === date.slice(0, 7))
    return i >= 0 ? i : null
  }

  // week: the last week that starts on or before the date
  let found: number | null = null
  labels.forEach((l, i) => {
    if (l !== '__blank__' && day(l) <= date) found = i
  })
  if (found === null) return null
  const start = new Date(day(labels[found])).getTime()
  return new Date(date).getTime() - start < 7 * DAY_MS ? found : null
}

type Marker = { index: number; x: number; notes: Annotation[] }

// eslint-disable-next-line @typescript-eslint/no-explicit-any
type ChartLike = any

function markersFor(
  chart: ChartLike,
  labels: string[],
  interval: string,
  annotations: Annotation[]
): Marker[] {
  if (!chart || !chart.scales?.x || !labels?.length) return []
  const byIndex = new Map<number, Annotation[]>()

  annotations.forEach((a) => {
    const index = bucketIndex(labels, interval, a.date)
    if (index === null) return
    byIndex.set(index, [...(byIndex.get(index) || []), a])
  })

  return Array.from(byIndex.entries()).map(([index, notes]) => ({
    index,
    x: chart.scales.x.getPixelForValue(index),
    notes
  }))
}

export function formatNoteDate(date: string) {
  const d = new Date(`${date}T00:00:00`)
  return d.toLocaleDateString('en-GB', {
    weekday: 'short',
    day: 'numeric',
    month: 'short',
    year: 'numeric'
  })
}

// ---------- the layer over the graph ----------

export function AnnotationLayer({
  chart,
  version,
  labels,
  interval,
  annotations,
  canEdit,
  onEdit,
  onDelete
}: {
  chart: ChartLike
  version: number
  labels: string[]
  interval: string
  annotations: Annotation[]
  canEdit: boolean
  onEdit: (a: Annotation) => void
  onDelete: (a: Annotation) => void
}) {
  const [open, setOpen] = useState<number | null>(null)

  if (!chart || !chart.chartArea || annotations.length === 0) return null

  const canvas: HTMLCanvasElement = chart.canvas
  const area = chart.chartArea
  const offsetTop = canvas.offsetTop
  const offsetLeft = canvas.offsetLeft
  const markers = markersFor(chart, labels, interval, annotations)

  return (
    <div data-version={version}>
      {markers.map((m) => (
        <div
          key={m.index}
          className="absolute z-10"
          style={{
            left: offsetLeft + m.x,
            top: offsetTop + area.top,
            height: area.bottom - area.top
          }}
        >
          <div className="absolute inset-y-0 -left-px border-l border-dashed border-indigo-400/70 dark:border-indigo-400/50 pointer-events-none" />
          <div
            className="absolute bottom-1 -translate-x-1/2"
            onMouseEnter={() => setOpen(m.index)}
            onMouseLeave={() => setOpen((o) => (o === m.index ? null : o))}
          >
            <button
              type="button"
              aria-label={`${m.notes.length} annotation${m.notes.length === 1 ? '' : 's'}`}
              onClick={() => setOpen((o) => (o === m.index ? null : m.index))}
              className="flex items-center justify-center min-w-5 h-5 px-1 rounded-full bg-indigo-600 text-white text-[10px] font-bold ring-2 ring-white dark:ring-gray-900 cursor-pointer"
            >
              {m.notes.length > 1 ? (
                m.notes.length
              ) : (
                <NoteIcon className="size-3" />
              )}
            </button>
            {open === m.index && (
              <div
                className={`absolute bottom-full mb-2 pt-1 ${
                  m.x > (area.right + area.left) / 2 ? 'right-0' : 'left-0'
                }`}
              >
                <div className="w-72 rounded-md bg-white dark:bg-gray-800 shadow-lg ring-1 ring-black/5 dark:ring-white/10 p-3 flex flex-col gap-y-3">
                  {m.notes.map((note) => (
                    <div key={note.id} className="group/note text-sm">
                      <div className="flex items-center justify-between gap-x-2">
                        <span className="text-xs font-medium text-gray-500 dark:text-gray-400">
                          {formatNoteDate(note.date)}
                          {note.site ? ` · ${note.site}` : ''}
                        </span>
                        {canEdit && (
                          <span className="flex items-center gap-x-1.5">
                            <button
                              type="button"
                              title="Edit"
                              onClick={() => {
                                setOpen(null)
                                onEdit(note)
                              }}
                              className="text-gray-400 hover:text-gray-700 dark:hover:text-gray-200"
                            >
                              <PencilIcon className="size-3.5" />
                            </button>
                            <button
                              type="button"
                              title="Delete"
                              onClick={() => onDelete(note)}
                              className="text-gray-400 hover:text-red-600"
                            >
                              <TrashIcon className="size-3.5" />
                            </button>
                          </span>
                        )}
                      </div>
                      <p className="mt-0.5 text-gray-900 dark:text-gray-100 whitespace-pre-line break-words">
                        {note.text}
                      </p>
                      {note.author && (
                        <p className="mt-0.5 text-xs text-gray-400 dark:text-gray-500">
                          {note.author}
                        </p>
                      )}
                    </div>
                  ))}
                </div>
              </div>
            )}
          </div>
        </div>
      ))}
    </div>
  )
}

// ---------- add / edit ----------

export function AnnotationButton({
  site,
  canEdit,
  defaultDate,
  editing,
  onClose,
  onSaved
}: {
  site: PlausibleSite
  canEdit: boolean
  defaultDate: string
  editing: Annotation | null
  onClose: () => void
  onSaved: () => void
}) {
  const [open, setOpen] = useState(false)
  const [date, setDate] = useState(defaultDate)
  const [text, setText] = useState('')
  const [error, setError] = useState<string | null>(null)
  const [saving, setSaving] = useState(false)
  const ref = useRef<HTMLDivElement>(null)

  useEffect(() => {
    if (editing) {
      setDate(editing.date)
      setText(editing.text)
      setError(null)
      setOpen(true)
    }
  }, [editing])

  useEffect(() => {
    if (!open) return
    const close = (e: MouseEvent) => {
      if (ref.current && !ref.current.contains(e.target as Node)) hide()
    }
    document.addEventListener('mousedown', close)
    return () => document.removeEventListener('mousedown', close)
  })

  if (!canEdit) return null

  function show() {
    setDate(defaultDate)
    setText('')
    setError(null)
    setOpen(true)
  }

  function hide() {
    setOpen(false)
    onClose()
  }

  async function submit(e: React.FormEvent) {
    e.preventDefault()
    setSaving(true)
    setError(null)
    try {
      await saveAnnotation(site, { id: editing?.id, date, text })
      setOpen(false)
      onClose()
      onSaved()
    } catch (err) {
      setError(
        (err as { payload?: { error?: string } })?.payload?.error ||
          'Could not save the annotation'
      )
    } finally {
      setSaving(false)
    }
  }

  return (
    <div className="relative" ref={ref}>
      <button
        type="button"
        title="Add annotation"
        aria-label="Add annotation"
        onClick={() => (open ? hide() : show())}
        className="flex items-center text-gray-700 dark:text-gray-300 hover:text-indigo-600 dark:hover:text-indigo-500"
      >
        <NotePlusIcon className="size-4" />
      </button>
      {open && (
        <form
          onSubmit={submit}
          className="absolute right-0 top-full mt-2 z-20 w-80 rounded-md bg-white dark:bg-gray-800 shadow-lg ring-1 ring-black/5 dark:ring-white/10 p-4 flex flex-col gap-y-3 text-sm"
        >
          <p className="font-medium text-gray-900 dark:text-gray-100">
            {editing ? 'Edit annotation' : 'Add annotation'}
          </p>
          <label className="flex flex-col gap-y-1">
            <span className="text-xs text-gray-500 dark:text-gray-400">
              Date
            </span>
            <input
              type="date"
              value={date}
              required
              onChange={(e) => setDate(e.target.value)}
              className="rounded-md border border-gray-300 dark:border-gray-700 bg-white dark:bg-gray-900 px-2.5 py-1.5 text-gray-900 dark:text-gray-100 dark:[color-scheme:dark] focus:border-indigo-500 focus:ring-indigo-500"
            />
          </label>
          <label className="flex flex-col gap-y-1">
            <span className="text-xs text-gray-500 dark:text-gray-400">
              Note
            </span>
            <textarea
              value={text}
              required
              maxLength={280}
              rows={3}
              placeholder="e.g. Launched on Product Hunt"
              onChange={(e) => setText(e.target.value)}
              className="rounded-md border border-gray-300 dark:border-gray-700 bg-white dark:bg-gray-900 px-2.5 py-1.5 text-gray-900 dark:text-gray-100 placeholder:text-gray-400 focus:border-indigo-500 focus:ring-indigo-500 resize-none"
            />
          </label>
          {error && <p className="text-red-600 dark:text-red-400">{error}</p>}
          <div className="flex justify-end gap-x-2">
            <button
              type="button"
              onClick={hide}
              className="rounded-md px-3 py-1.5 font-medium text-gray-700 dark:text-gray-200 hover:bg-gray-100 dark:hover:bg-gray-700"
            >
              Cancel
            </button>
            <button
              type="submit"
              disabled={saving}
              className="rounded-md px-3 py-1.5 font-medium bg-indigo-600 text-white hover:bg-indigo-700 disabled:opacity-60"
            >
              {saving ? 'Saving…' : 'Save'}
            </button>
          </div>
        </form>
      )}
    </div>
  )
}

export function confirmAndDelete(
  site: PlausibleSite,
  note: Annotation,
  onDone: () => void
) {
  if (window.confirm(`Delete the annotation "${note.text}"?`)) {
    deleteAnnotation(site, note.id).then(onDone, onDone)
  }
}

// ---------- icons (Heroicons outline) ----------

function NoteIcon({ className }: { className?: string }) {
  return (
    <svg
      className={className}
      viewBox="0 0 20 20"
      fill="currentColor"
      aria-hidden="true"
    >
      <path d="M3.5 2A1.5 1.5 0 0 0 2 3.5v13A1.5 1.5 0 0 0 3.5 18h9.379a1.5 1.5 0 0 0 1.06-.44l3.622-3.62a1.5 1.5 0 0 0 .439-1.061V3.5A1.5 1.5 0 0 0 16.5 2h-13Zm2.25 4a.75.75 0 0 0 0 1.5h8.5a.75.75 0 0 0 0-1.5h-8.5Zm0 3.5a.75.75 0 0 0 0 1.5h5.5a.75.75 0 0 0 0-1.5h-5.5Z" />
    </svg>
  )
}

function NotePlusIcon({ className }: { className?: string }) {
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
      <path d="M14 3H6a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V9z" />
      <path d="M14 3v6h6" />
      <path d="M12 12v6" />
      <path d="M9 15h6" />
    </svg>
  )
}

function PencilIcon({ className }: { className?: string }) {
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
      <path d="M17 3a2.85 2.85 0 1 1 4 4L7.5 20.5 2 22l1.5-5.5Z" />
    </svg>
  )
}

function TrashIcon({ className }: { className?: string }) {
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
      <path d="M3 6h18" />
      <path d="M19 6v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V6" />
      <path d="M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2" />
    </svg>
  )
}
