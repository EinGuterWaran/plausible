// Plausible Plus: visitors on a globe, live and replayed over the last 24 hours.
// Drawn on a canvas with d3's orthographic projection and the world map that Plausible
// already ships, so there is no map provider that would learn about the visitors.
import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import * as d3 from 'd3'
import * as topojson from 'topojson-client'
import classNames from 'classnames'
import {
  ArrowsPointingInIcon,
  ArrowsPointingOutIcon,
  PauseIcon,
  PlayIcon,
  XMarkIcon
} from '@heroicons/react/20/solid'
import { GlobeAltIcon } from '@heroicons/react/24/outline'
import worldJson from 'visionscarto-world-atlas/world/110m.json'
import * as api from '../api'
import { apiPath } from '../util/url'
import { isModifierPressed, isTyping } from '../keybinding'
import { useSiteContext } from '../site-context'
import { SourceFavicon } from '../stats/sources/source-favicon'
import { VisitorPanel } from './visitor-panel'
import { flag, VisitorAvatar, visitorIdentity } from './visitor-identity'

type GlobeVisitor = {
  key: string
  id: string
  site: string
  lat: number | null
  lng: number | null
  approximate: boolean
  country_code: string | null
  country: string | null
  city: string | null
  source: string | null
  browser: string | null
  os: string | null
  device: string | null
}

type GlobeEvent = {
  v: string
  t: number
  type: 'page' | 'goal' | 'event'
  label: string
}

type Snapshot = {
  now: number
  hours: number
  sites: string[]
  visitors: GlobeVisitor[]
  events: GlobeEvent[]
}

/** same as Plausible's "current visitors" */
const ONLINE_SECONDS = 5 * 60
/** in the replay visitors stay a bit longer, 24 hours pass in about a minute */
const REPLAY_VISIBLE_SECONDS = 15 * 60
const REPLAY_SPEED = 1440
const TRACE_SECONDS = 24 * 3600
const POLL_MS = 10_000
const BINS = 96

// ---------- button in the top bar ----------

export function GlobeButton() {
  const site = useSiteContext()
  const [open, setOpen] = useState(false)
  const available = !site.embedded && !site.shared

  useEffect(() => {
    if (!available) return
    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'g' && !isModifierPressed(event) && !isTyping(event)) {
        setOpen(true)
      }
    }
    document.addEventListener('keydown', onKey)
    return () => document.removeEventListener('keydown', onKey)
  }, [available])

  if (!available) return null

  return (
    <>
      <button
        type="button"
        title="Show visitors on the globe (G)"
        aria-label="Show visitors on the globe"
        onClick={() => setOpen(true)}
        className="flex items-center justify-center size-8 -ml-2 rounded-md text-gray-500 hover:text-indigo-600 hover:bg-gray-200/60 dark:text-gray-400 dark:hover:text-indigo-400 dark:hover:bg-gray-800"
      >
        <GlobeAltIcon className="size-5" />
      </button>
      {open && <Globe onClose={() => setOpen(false)} />}
    </>
  )
}

// ---------- data ----------

function useGlobeData() {
  const site = useSiteContext()
  const visitors = useRef(new Map<string, GlobeVisitor>())
  const events = useRef<GlobeEvent[]>([])
  // server time minus browser time, a wrong clock must not hide the visitors
  const offset = useRef(0)
  const [version, setVersion] = useState(0)
  const [state, setState] = useState<'loading' | 'ready' | 'failed'>('loading')

  useEffect(() => {
    let cancelled = false
    let since: number | null = null
    let timer: ReturnType<typeof setTimeout>

    const load = async () => {
      try {
        const path = apiPath(site, '/plus-globe').replace(/\/$/, '')
        const data: Snapshot = await api.get(
          since ? `${path}?since=${since}` : path
        )
        if (cancelled) return
        since = data.now
        offset.current = data.now - Date.now() / 1000

        const known = new Set(
          events.current.slice(-2000).map((e) => `${e.v}|${e.t}|${e.label}`)
        )
        const fresh = data.events.filter(
          (e) => !known.has(`${e.v}|${e.t}|${e.label}`)
        )
        data.visitors.forEach((v) => {
          if (!visitors.current.has(v.key)) visitors.current.set(v.key, v)
        })
        if (fresh.length > 0) {
          const oldest = data.now - TRACE_SECONDS
          events.current = [...events.current, ...fresh]
            .filter((e) => e.t >= oldest)
            .sort((a, b) => a.t - b.t)
        }
        setState('ready')
        setVersion((v) => v + 1)
      } catch {
        if (!cancelled && since === null) setState('failed')
      }
      if (!cancelled) timer = setTimeout(load, POLL_MS)
    }
    load()

    return () => {
      cancelled = true
      clearTimeout(timer)
    }
  }, [site])

  const now = useCallback(() => Date.now() / 1000 + offset.current, [])
  return { visitors, events, now, version, state }
}

type Presence = { visitor: GlobeVisitor; event: GlobeEvent }

/** Last event per visitor in the `seconds` before `time`, newest first. */
function presentAt(
  events: GlobeEvent[],
  visitors: Map<string, GlobeVisitor>,
  time: number,
  seconds: number
): Presence[] {
  const result = new Map<string, Presence>()
  const end = d3.bisector((e: GlobeEvent) => e.t).right(events, time)
  for (let i = end - 1; i >= 0 && events[i].t > time - seconds; i--) {
    const event = events[i]
    const visitor = visitors.get(event.v)
    if (visitor && !result.has(event.v)) result.set(event.v, { visitor, event })
  }
  return Array.from(result.values())
}

// ---------- drawing ----------

// @ts-expect-error strings in worldJson are not recognized as the enum values of the library
const land = topojson.merge(worldJson, worldJson.objects.countries.geometries)
const borders = topojson.mesh(
  // @ts-expect-error see above
  worldJson,
  worldJson.objects.countries,
  (a: unknown, b: unknown) => a !== b
)

const STARS = Array.from({ length: 220 }, (_, i) => ({
  x: (Math.sin(i * 127.1) * 43758.5453) % 1,
  y: (Math.sin(i * 311.7) * 24634.6345) % 1,
  r: 0.4 + (i % 5) * 0.18
}))

const faceImages = new Map<string, HTMLImageElement>()
function faceImage(src: string) {
  let image = faceImages.get(src)
  if (!image) {
    image = new Image()
    image.src = src
    faceImages.set(src, image)
  }
  return image
}

/** Where the sun is overhead, good to about a degree. */
export function sunPosition(unix: number): [number, number] {
  const days = unix / 86400 - 10957.5
  const anomaly = ((357.529 + 0.98560028 * days) * Math.PI) / 180
  const mean = 280.459 + 0.98564736 * days
  const longitude =
    ((mean + 1.915 * Math.sin(anomaly) + 0.02 * Math.sin(2 * anomaly)) *
      Math.PI) /
    180
  const tilt = (23.439 * Math.PI) / 180
  const declination = Math.asin(Math.sin(tilt) * Math.sin(longitude))
  const ascension = Math.atan2(
    Math.cos(tilt) * Math.sin(longitude),
    Math.cos(longitude)
  )
  const sidereal = 280.46061837 + 360.98564736629 * days
  const lng = (ascension * 180) / Math.PI - sidereal
  return [
    ((((lng + 180) % 360) + 360) % 360) - 180,
    (declination * 180) / Math.PI
  ]
}

/** Spreads visitors of the same city a little, and of an unknown city a bit more. */
function position(visitor: GlobeVisitor): [number, number] | null {
  if (visitor.lat === null || visitor.lng === null) return null
  let h = 0
  for (const c of visitor.key) h = (Math.imul(h, 31) + c.charCodeAt(0)) >>> 0
  const angle = (h % 360) * (Math.PI / 180)
  const distance =
    (((h >>> 9) % 100) / 100) * (visitor.approximate ? 1.6 : 0.35)
  return [
    visitor.lng + Math.cos(angle) * distance,
    Math.max(-89, Math.min(89, visitor.lat + Math.sin(angle) * distance))
  ]
}

// ---------- the globe ----------

function Globe({ onClose }: { onClose: () => void }) {
  const site = useSiteContext()
  const { visitors, events, now, version, state } = useGlobeData()
  const root = useRef<HTMLDivElement>(null)
  const canvas = useRef<HTMLCanvasElement>(null)

  /** null: live, otherwise the moment that is replayed */
  const [cursor, setCursor] = useState<number | null>(null)
  const [playing, setPlaying] = useState(false)
  const [selected, setSelected] = useState<string | null>(null)
  const [journey, setJourney] = useState<GlobeVisitor | null>(null)
  const [fullscreen, setFullscreen] = useState(false)
  const [clock, setClock] = useState(() => now())

  const time = cursor ?? clock

  // clock for "x min ago" and for visitors who leave
  useEffect(() => {
    const timer = setInterval(() => setClock(now()), 5000)
    return () => clearInterval(timer)
  }, [now])
  useEffect(() => setClock(now()), [version, now])

  // replay
  useEffect(() => {
    if (!playing) return
    let last = performance.now()
    const timer = setInterval(() => {
      const t = performance.now()
      const elapsed = (t - last) / 1000
      last = t
      setCursor((c) => {
        const next = (c ?? now() - TRACE_SECONDS) + elapsed * REPLAY_SPEED
        if (next >= now()) {
          setPlaying(false)
          return null
        }
        return next
      })
    }, 100)
    return () => clearInterval(timer)
  }, [playing, now])

  const present = useMemo(
    () =>
      presentAt(
        events.current,
        visitors.current,
        time,
        cursor === null ? ONLINE_SECONDS : REPLAY_VISIBLE_SECONDS
      ),
    // version: new data in the refs
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [time, cursor, version]
  )
  const traces = useMemo(
    () => presentAt(events.current, visitors.current, now(), TRACE_SECONDS),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [version]
  )
  const feed = useMemo(() => {
    const end = d3.bisector((e: GlobeEvent) => e.t).right(events.current, time)
    return events.current.slice(Math.max(0, end - 5), end).reverse()
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [time, version])

  const view = useRef({
    rotation: [-10, -25] as [number, number],
    zoom: 1,
    target: null as [number, number] | null,
    touchedAt: 0
  })
  const drawn = useRef<{ key: string; x: number; y: number; r: number }[]>([])
  const scene = useRef({ present, traces, time, selected })
  scene.current = { present, traces, time, selected }

  // start where the visitors are
  const centered = useRef(false)
  useEffect(() => {
    if (centered.current || traces.length === 0) return
    const first = (present.length > 0 ? present : traces)
      .map((p) => position(p.visitor))
      .find((p) => p !== null)
    if (first) {
      centered.current = true
      view.current.rotation = [
        -first[0],
        -Math.max(-40, Math.min(40, first[1]))
      ]
    }
  }, [present, traces])

  const select = useCallback(
    (key: string | null) => {
      setSelected(key)
      const visitor = key ? visitors.current.get(key) : null
      const point = visitor ? position(visitor) : null
      view.current.target = point ? [-point[0], -point[1]] : null
      view.current.touchedAt = performance.now()
    },
    [visitors]
  )

  // drawing loop
  useEffect(() => {
    const element = canvas.current
    const context = element?.getContext('2d')
    if (!element || !context) return
    const still = window.matchMedia('(prefers-reduced-motion: reduce)').matches
    let frame = 0
    let last = performance.now()

    const draw = (t: number) => {
      frame = requestAnimationFrame(draw)
      const dt = Math.min(t - last, 100)
      last = t
      const ratio = Math.min(window.devicePixelRatio || 1, 2)
      const width = element.clientWidth
      const height = element.clientHeight
      if (
        element.width !== Math.round(width * ratio) ||
        element.height !== Math.round(height * ratio)
      ) {
        element.width = Math.round(width * ratio)
        element.height = Math.round(height * ratio)
      }
      context.setTransform(ratio, 0, 0, ratio, 0, 0)

      const v = view.current
      if (v.target) {
        const dx =
          ((((v.target[0] - v.rotation[0] + 180) % 360) + 360) % 360) - 180
        const dy = v.target[1] - v.rotation[1]
        const ease = still ? 1 : 1 - Math.pow(0.004, dt / 1000)
        v.rotation = [v.rotation[0] + dx * ease, v.rotation[1] + dy * ease]
        if (Math.abs(dx) + Math.abs(dy) < 0.05) v.target = null
      } else if (!still && !scene.current.selected && t - v.touchedAt > 6000) {
        v.rotation = [v.rotation[0] + dt * 0.004, v.rotation[1]]
      }

      const wide = width >= 768
      const radius =
        Math.min(width * (wide ? 0.5 : 0.46), height * (wide ? 0.42 : 0.36)) *
        v.zoom
      const center: [number, number] = [
        // the panel on the left takes some room
        width / 2 + (wide ? Math.min(120, width * 0.08) : 0),
        height / 2 - (wide ? 24 : 40)
      ]
      const projection = d3
        .geoOrthographic()
        .scale(radius)
        .translate(center)
        .rotate([v.rotation[0], v.rotation[1]])
        .clipAngle(90)
        .precision(0.5)
      const path = d3.geoPath(projection, context)

      context.fillStyle = '#09090b'
      context.fillRect(0, 0, width, height)
      context.fillStyle = 'rgba(255,255,255,0.35)'
      for (const star of STARS) {
        context.beginPath()
        context.arc(
          Math.abs(star.x) * width,
          Math.abs(star.y) * height,
          star.r,
          0,
          7
        )
        context.fill()
      }

      const glow = context.createRadialGradient(
        ...center,
        radius * 0.96,
        ...center,
        radius * 1.14
      )
      glow.addColorStop(0, 'rgba(99,102,241,0.45)')
      glow.addColorStop(1, 'rgba(99,102,241,0)')
      context.fillStyle = glow
      context.beginPath()
      context.arc(...center, radius * 1.14, 0, 7)
      context.fill()

      context.fillStyle = '#16183a'
      context.beginPath()
      context.arc(...center, radius, 0, 7)
      context.fill()

      context.beginPath()
      path(land)
      context.fillStyle = '#4348a0'
      context.fill()
      context.beginPath()
      path(borders)
      context.strokeStyle = 'rgba(22,24,58,0.9)'
      context.lineWidth = 0.7
      context.stroke()

      const [sunLng, sunLat] = sunPosition(scene.current.time)
      context.beginPath()
      path(
        d3
          .geoCircle()
          .center([sunLng + 180, -sunLat])
          .radius(90)()
      )
      context.fillStyle = 'rgba(5,6,20,0.42)'
      context.fill()

      const middle: [number, number] = [-v.rotation[0], -v.rotation[1]]
      const project = (visitor: GlobeVisitor) => {
        const point = position(visitor)
        if (!point || d3.geoDistance(point, middle) > Math.PI / 2 - 0.05) {
          return null
        }
        return projection(point)
      }

      const here = new Set(scene.current.present.map((p) => p.visitor.key))
      const hits: typeof drawn.current = []

      // everyone of the last 24 hours as small dots
      context.fillStyle = 'rgba(165,180,252,0.55)'
      for (const { visitor } of scene.current.traces) {
        if (here.has(visitor.key)) continue
        const xy = project(visitor)
        if (!xy) continue
        context.beginPath()
        context.arc(xy[0], xy[1], 2, 0, 7)
        context.fill()
        hits.push({ key: visitor.key, x: xy[0], y: xy[1], r: 7 })
      }

      // who is here now, oldest first so that the newest are on top
      for (const { visitor, event } of [...scene.current.present].reverse()) {
        const xy = project(visitor)
        if (!xy) continue
        const { color, softColor, face } = visitorIdentity(
          visitor.id,
          visitor.country_code
        )
        const chosen = visitor.key === scene.current.selected
        const r = chosen ? 24 : 17
        const phase = still ? 0.4 : (t / 1800 + (event.t % 7) / 7) % 1

        context.beginPath()
        context.arc(xy[0], xy[1], r + phase * 16, 0, 7)
        context.strokeStyle = event.type === 'goal' ? '#22c55e' : color
        context.globalAlpha = 1 - phase
        context.lineWidth = event.type === 'goal' ? 3 : 1.5
        context.stroke()
        context.globalAlpha = 1

        context.beginPath()
        context.arc(xy[0], xy[1], r, 0, 7)
        context.fillStyle = softColor
        context.fill()
        const image = faceImage(face)
        if (image.complete && image.naturalWidth > 0) {
          context.save()
          context.clip()
          context.drawImage(image, xy[0] - r, xy[1] - r, r * 2, r * 2)
          context.restore()
        }
        context.lineWidth = 2
        context.strokeStyle = event.type === 'goal' ? '#22c55e' : color
        context.stroke()
        hits.push({ key: visitor.key, x: xy[0], y: xy[1], r: r + 4 })
      }

      // a small dot that was picked in the list
      const chosen = scene.current.selected
      if (chosen && !here.has(chosen)) {
        const hit = hits.find((h) => h.key === chosen)
        if (hit) {
          context.beginPath()
          context.arc(hit.x, hit.y, 7, 0, 7)
          context.strokeStyle = '#fff'
          context.lineWidth = 2
          context.stroke()
        }
      }
      drawn.current = hits
    }

    frame = requestAnimationFrame(draw)
    return () => cancelAnimationFrame(frame)
  }, [])

  // drag, zoom and click
  useEffect(() => {
    const element = canvas.current
    if (!element) return
    const pointers = new Map<number, { x: number; y: number }>()
    let moved = 0
    let pinch = 0

    const down = (e: PointerEvent) => {
      element.setPointerCapture(e.pointerId)
      pointers.set(e.pointerId, { x: e.clientX, y: e.clientY })
      moved = 0
      pinch = 0
      view.current.target = null
    }
    const move = (e: PointerEvent) => {
      const v = view.current
      const previous = pointers.get(e.pointerId)
      if (!previous) {
        element.style.cursor = hitAt(e) ? 'pointer' : 'grab'
        return
      }
      v.touchedAt = performance.now()
      const dx = e.clientX - previous.x
      const dy = e.clientY - previous.y
      moved += Math.abs(dx) + Math.abs(dy)
      pointers.set(e.pointerId, { x: e.clientX, y: e.clientY })
      if (pointers.size === 2) {
        const [a, b] = Array.from(pointers.values())
        const distance = Math.hypot(a.x - b.x, a.y - b.y)
        if (pinch) zoomBy(distance / pinch)
        pinch = distance
      } else {
        const speed = 0.25 / v.zoom
        v.rotation = [
          v.rotation[0] + dx * speed,
          Math.max(-85, Math.min(85, v.rotation[1] - dy * speed))
        ]
      }
    }
    const up = (e: PointerEvent) => {
      const wasDown = pointers.delete(e.pointerId)
      if (e.type === 'pointerup' && wasDown && moved < 6) {
        select(hitAt(e)?.key ?? null)
      }
    }
    const hitAt = (e: PointerEvent) => {
      const box = element.getBoundingClientRect()
      const x = e.clientX - box.left
      const y = e.clientY - box.top
      return [...drawn.current]
        .reverse()
        .find((h) => Math.hypot(h.x - x, h.y - y) <= h.r)
    }
    const zoomBy = (factor: number) => {
      view.current.zoom = Math.max(0.7, Math.min(8, view.current.zoom * factor))
      view.current.touchedAt = performance.now()
    }
    const wheel = (e: WheelEvent) => {
      e.preventDefault()
      zoomBy(Math.exp(-e.deltaY * 0.0015))
    }

    element.addEventListener('pointerdown', down)
    element.addEventListener('pointermove', move)
    element.addEventListener('pointerup', up)
    element.addEventListener('pointercancel', up)
    element.addEventListener('wheel', wheel, { passive: false })
    return () => {
      element.removeEventListener('pointerdown', down)
      element.removeEventListener('pointermove', move)
      element.removeEventListener('pointerup', up)
      element.removeEventListener('pointercancel', up)
      element.removeEventListener('wheel', wheel)
    }
  }, [select])

  // Escape goes one step back: journey (closes itself), selection, globe
  useEffect(() => {
    if (journey) return
    const onKey = (event: KeyboardEvent) => {
      // the dashboard below has shortcuts of its own
      event.stopPropagation()
      if (event.type === 'keydown' && event.key === 'Escape') {
        if (selected) select(null)
        else onClose()
      }
    }
    window.addEventListener('keydown', onKey, true)
    window.addEventListener('keyup', onKey, true)
    return () => {
      window.removeEventListener('keydown', onKey, true)
      window.removeEventListener('keyup', onKey, true)
    }
  }, [journey, selected, select, onClose])

  useEffect(() => {
    root.current?.focus()
    const overflow = document.body.style.overflow
    document.body.style.overflow = 'hidden'
    const onChange = () => setFullscreen(!!document.fullscreenElement)
    document.addEventListener('fullscreenchange', onChange)
    return () => {
      document.body.style.overflow = overflow
      document.removeEventListener('fullscreenchange', onChange)
      if (document.fullscreenElement) document.exitFullscreen().catch(() => {})
    }
  }, [])

  // with only a handful of people a breakdown says nothing, then show the last 24 hours
  const breakdownOf = present.length >= 5 ? present : traces
  const selectedVisitor = selected ? visitors.current.get(selected) : undefined
  const selectedEvent = selected
    ? d3
        .reverse(events.current)
        .find((e: GlobeEvent) => e.v === selected && e.t <= time)
    : undefined
  const several = site.isConsolidatedView

  return createPortal(
    <div
      ref={root}
      role="dialog"
      aria-modal="true"
      aria-label="Visitors on the globe"
      tabIndex={-1}
      className="fixed inset-0 z-50 bg-gray-950 text-gray-100 outline-hidden"
    >
      <canvas
        ref={canvas}
        className="absolute inset-0 size-full touch-none"
        aria-hidden="true"
      />

      {/* who is here */}
      <div className="absolute left-3 top-3 md:left-6 md:top-6 w-56 md:w-72 rounded-lg bg-gray-900/85 ring-1 ring-white/10 p-4">
        <p className="flex items-center gap-x-2 text-sm font-medium text-gray-300">
          <span
            className={classNames(
              'size-2 rounded-full',
              cursor === null ? 'bg-green-500' : 'bg-amber-400'
            )}
          />
          {cursor === null ? 'Live' : `Replay, ${clockOf(cursor)}`}
        </p>
        <p className="mt-1 text-lg font-bold" aria-live="polite">
          {state === 'loading'
            ? 'Loading visitors…'
            : state === 'failed'
              ? 'Visitors could not be loaded'
              : `${present.length} ${present.length === 1 ? 'visitor' : 'visitors'} ${cursor === null ? 'online' : ''}`}
        </p>
        <p className="text-sm text-gray-400 truncate">
          {several ? 'on all sites' : `on ${site.domain}`}
          {traces.length > 0 &&
            `, ${traces.length.toLocaleString('en-US')} in 24 h`}
        </p>
        {breakdownOf.length > 0 && (
          <div className="hidden md:block mt-4 border-t border-white/10 pt-3 text-sm">
            <p className="text-gray-400">
              {breakdownOf === traces
                ? 'Last 24 hours'
                : cursor === null
                  ? 'Online now'
                  : 'At this moment'}
            </p>
            <div className="mt-2 grid grid-cols-2 gap-x-4">
              <Top
                of={breakdownOf}
                by={(v) => v.source || 'Direct'}
                icon={(name) => (
                  <SourceFavicon
                    name={name === 'Direct' ? 'Direct / None' : name}
                    className="size-3.5 shrink-0"
                  />
                )}
              />
              <Top
                of={breakdownOf}
                by={(v) => (several ? v.site : v.country || 'Unknown')}
                icon={(_, visitor) =>
                  several ? (
                    <img
                      alt=""
                      src={`/favicon/sources/${encodeURIComponent(visitor.site)}?v=2`}
                      className="size-3.5 shrink-0"
                    />
                  ) : (
                    <span className="text-xs">
                      {flag(visitor.country_code)}
                    </span>
                  )
                }
              />
            </div>
          </div>
        )}
      </div>

      <div className="absolute right-3 top-3 md:right-6 md:top-6 flex gap-x-2">
        {document.fullscreenEnabled && (
          <IconButton
            label={fullscreen ? 'Leave full screen' : 'Full screen'}
            onClick={() =>
              fullscreen
                ? document.exitFullscreen()
                : root.current?.requestFullscreen()
            }
          >
            {fullscreen ? (
              <ArrowsPointingInIcon className="size-5" />
            ) : (
              <ArrowsPointingOutIcon className="size-5" />
            )}
          </IconButton>
        )}
        <IconButton label="Close the globe" onClick={onClose}>
          <XMarkIcon className="size-5" />
        </IconButton>
      </div>

      <div className="absolute inset-x-3 bottom-3 md:inset-x-6 md:bottom-6 flex flex-col gap-y-3 pointer-events-none [&>*]:pointer-events-auto">
        {selectedVisitor ? (
          <div className="w-full md:w-96 rounded-lg bg-gray-900/90 ring-1 ring-white/10 p-4 text-sm">
            <div className="flex items-center gap-x-3">
              <VisitorAvatar
                id={selectedVisitor.id}
                countryCode={selectedVisitor.country_code}
              />
              <div className="min-w-0 flex-1">
                <p className="font-bold">
                  {
                    visitorIdentity(
                      selectedVisitor.id,
                      selectedVisitor.country_code
                    ).name
                  }
                </p>
                <p className="text-gray-400 truncate">
                  {[
                    [selectedVisitor.city, selectedVisitor.country]
                      .filter(Boolean)
                      .join(', '),
                    selectedVisitor.source || 'Direct',
                    selectedVisitor.device
                  ]
                    .filter(Boolean)
                    .join(' · ')}
                </p>
              </div>
              <button
                type="button"
                aria-label="Deselect"
                onClick={() => select(null)}
                className="self-start text-gray-400 hover:text-white"
              >
                <XMarkIcon className="size-5" />
              </button>
            </div>
            {selectedEvent && (
              <p className="mt-3 break-words">
                <EventText
                  event={selectedEvent}
                  site={several ? selectedVisitor.site : ''}
                />
                <span className="text-gray-400">
                  , {ago(time - selectedEvent.t)}
                </span>
              </p>
            )}
            <button
              type="button"
              onClick={() => setJourney(selectedVisitor)}
              className="mt-3 font-medium text-indigo-400 hover:text-indigo-300"
            >
              Show the whole journey
            </button>
          </div>
        ) : (
          <ul className="w-full md:w-96 text-sm">
            {feed.map((event, i) => {
              const visitor = visitors.current.get(event.v)
              if (!visitor) return null
              return (
                <li
                  key={`${event.v}${event.t}${event.label}`}
                  className={classNames({ 'hidden md:block': i > 1 })}
                  style={{ opacity: 1 - i * 0.15 }}
                >
                  <button
                    type="button"
                    onClick={() => select(event.v)}
                    className="w-full flex items-center gap-x-2.5 rounded-md px-2 py-1.5 text-left hover:bg-white/10"
                  >
                    <VisitorAvatar
                      id={visitor.id}
                      countryCode={visitor.country_code}
                      size="sm"
                    />
                    <span className="min-w-0 flex-1 truncate">
                      <span className="text-gray-400">
                        {flag(visitor.country_code)}{' '}
                        {visitor.city || visitor.country || 'Somebody'}
                      </span>{' '}
                      <EventText
                        event={event}
                        site={several ? visitor.site : ''}
                      />
                    </span>
                    <span className="shrink-0 text-gray-400 tabular-nums">
                      {ago(time - event.t)}
                    </span>
                  </button>
                </li>
              )
            })}
          </ul>
        )}

        {state === 'ready' && (
          <Timeline
            events={events.current}
            now={clock}
            cursor={cursor}
            playing={playing}
            onPlay={() => {
              if (!playing && cursor === null) {
                setCursor(now() - TRACE_SECONDS)
              }
              setPlaying(!playing)
            }}
            onSeek={(t) => {
              setPlaying(false)
              setCursor(t)
            }}
            onLive={() => {
              setPlaying(false)
              setCursor(null)
            }}
          />
        )}
      </div>

      {journey && (
        <VisitorPanel
          domain={journey.site}
          id={journey.id}
          countryCode={journey.country_code}
          date={new Date((selectedEvent?.t ?? time) * 1000)
            .toISOString()
            .slice(0, 10)}
          onClose={() => setJourney(null)}
        />
      )}
    </div>,
    document.body
  )
}

function ago(seconds: number) {
  if (seconds < 60) return 'now'
  if (seconds < 3600) return `${Math.floor(seconds / 60)} min ago`
  return `${Math.floor(seconds / 3600)} h ago`
}

const clockOf = (unix: number) =>
  new Date(unix * 1000).toLocaleTimeString('en-GB', {
    hour: '2-digit',
    minute: '2-digit'
  })

const EventText = ({
  event,
  site = ''
}: {
  event: GlobeEvent
  site?: string
}) =>
  event.type === 'page' ? (
    <>
      viewed {site}
      {event.label}
    </>
  ) : (
    <span
      className={classNames({
        'font-medium text-green-400': event.type === 'goal'
      })}
    >
      {event.type === 'goal' ? 'reached' : 'triggered'} {event.label}
      {site && ` on ${site}`}
    </span>
  )

function IconButton({
  label,
  onClick,
  children
}: {
  label: string
  onClick: () => void
  children: React.ReactNode
}) {
  return (
    <button
      type="button"
      title={label}
      aria-label={label}
      onClick={onClick}
      className="flex items-center justify-center size-10 rounded-lg bg-gray-900/85 ring-1 ring-white/10 text-gray-300 hover:text-white hover:bg-gray-800"
    >
      {children}
    </button>
  )
}

function Top({
  of,
  by,
  icon
}: {
  of: Presence[]
  by: (visitor: GlobeVisitor) => string
  icon: (name: string, visitor: GlobeVisitor) => React.ReactNode
}) {
  const groups = d3
    .groups(of, (p) => by(p.visitor))
    .sort((a, b) => b[1].length - a[1].length)
    .slice(0, 4)
  return (
    <ul>
      {groups.map(([name, members]) => (
        <li key={name} className="flex items-center gap-x-1.5 py-0.5">
          {icon(name, members[0].visitor)}
          <span className="min-w-0 flex-1 truncate" title={name}>
            {name}
          </span>
          <span className="text-gray-400 tabular-nums">{members.length}</span>
        </li>
      ))}
    </ul>
  )
}

/** The last 24 hours as bars. Click or drag to go to a moment. */
function Timeline({
  events,
  now,
  cursor,
  playing,
  onPlay,
  onSeek,
  onLive
}: {
  events: GlobeEvent[]
  now: number
  cursor: number | null
  playing: boolean
  onPlay: () => void
  onSeek: (time: number) => void
  onLive: () => void
}) {
  const start = now - TRACE_SECONDS
  const bins = useMemo(() => {
    const sets = Array.from({ length: BINS }, () => new Set<string>())
    for (const event of events) {
      const i = Math.floor(((event.t - start) / TRACE_SECONDS) * BINS)
      if (i >= 0) sets[Math.min(i, BINS - 1)].add(event.v)
    }
    return sets.map((s) => s.size)
  }, [events, start])
  const max = Math.max(...bins, 1)
  const share = cursor === null ? 1 : (cursor - start) / TRACE_SECONDS

  return (
    <div className="flex items-center gap-x-3 rounded-lg bg-gray-900/85 ring-1 ring-white/10 px-3 py-2">
      <button
        type="button"
        aria-label={playing ? 'Pause' : 'Replay the last 24 hours'}
        title={playing ? 'Pause' : 'Replay the last 24 hours'}
        onClick={onPlay}
        className="flex items-center justify-center size-9 shrink-0 rounded-md hover:bg-white/10"
      >
        {playing ? (
          <PauseIcon className="size-5" />
        ) : (
          <PlayIcon className="size-5" />
        )}
      </button>
      <div className="relative flex-1 h-10">
        <div
          className="absolute inset-0 flex items-end gap-px"
          aria-hidden="true"
        >
          {bins.map((n, i) => (
            <span
              key={i}
              className={classNames(
                'flex-1 rounded-t-[1px]',
                (i + 0.5) / BINS <= share ? 'bg-indigo-400' : 'bg-gray-600'
              )}
              style={{
                height: n === 0 ? 1 : `${Math.max(8, (n / max) * 100)}%`
              }}
            />
          ))}
        </div>
        {cursor !== null && (
          <span
            className="absolute inset-y-0 w-0.5 -ml-px bg-white"
            style={{ left: `${share * 100}%` }}
          />
        )}
        <input
          type="range"
          aria-label="Moment of the last 24 hours"
          aria-valuetext={cursor === null ? 'Live' : clockOf(cursor)}
          min={start}
          max={now}
          step={60}
          value={cursor ?? now}
          onChange={(e) => onSeek(Number(e.target.value))}
          className="absolute inset-0 size-full opacity-0 cursor-pointer"
        />
      </div>
      <button
        type="button"
        onClick={onLive}
        disabled={cursor === null}
        className={classNames(
          'shrink-0 rounded-md px-3 py-1.5 text-sm font-medium',
          cursor === null
            ? 'text-green-400'
            : 'bg-white/10 text-white hover:bg-white/20'
        )}
      >
        {cursor === null ? 'Live' : 'Back to live'}
      </button>
    </div>
  )
}
