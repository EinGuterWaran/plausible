// Plausible Plus: a made-up name and face for a pseudonymous visitor id.
// "Clara Neumann" is easier to follow through a list, a journey and the globe than "#7E93".
// The name fits the country of the visitor, everything else is random and says nothing about
// the real person. The same id always gives the same name and face. Ids rotate daily, and so
// do they.
// Faces: Open Peeps by Pablo Stanley (CC0), /images/plus/visitors/0.webp to 159.webp. The
// first half goes with female names, the second half with male names.
import React from 'react'
import classNames from 'classnames'
import { randomName } from './visitor-names'

const FACES_PER_GENDER = 80

// strong color (rings on the globe), soft color (behind the face)
const COLORS: [string, string][] = [
  ['#f87171', '#fcb8b8'],
  ['#f59e0b', '#fbd08a'],
  ['#eab308', '#f6dc84'],
  ['#84cc16', '#c6e88f'],
  ['#10b981', '#8fdfc3'],
  ['#14b8a6', '#8fdfd6'],
  ['#38bdf8', '#a8e0fb'],
  ['#3b82f6', '#a9c8fb'],
  ['#6366f1', '#bcbdf9'],
  ['#8b5cf6', '#ceb9fb'],
  ['#ec4899', '#f7b0d3'],
  ['#fb7185', '#fdbfc9'],
  ['#6ee7b7', '#bdf4de'],
  ['#fdba74', '#fedfbe'],
  ['#c4b5fd', '#e2dbfe'],
  ['#94a3b8', '#cdd4de']
]

function hash(text: string) {
  let h = 2166136261
  for (let i = 0; i < text.length; i++) {
    h ^= text.charCodeAt(i)
    h = Math.imul(h, 16777619)
  }
  // final mixing, ids that differ in one digit should not end up as neighbours
  h ^= h >>> 15
  h = Math.imul(h, 2246822507)
  h ^= h >>> 13
  return h >>> 0
}

export function visitorIdentity(id: string, countryCode?: string | null) {
  const [color, softColor] = COLORS[hash(`color ${id}`) % COLORS.length]
  const gender = hash(`gender ${id}`) % 2 === 0 ? 'f' : 'm'
  const face =
    (hash(`face ${id}`) % FACES_PER_GENDER) +
    (gender === 'm' ? FACES_PER_GENDER : 0)
  return {
    name: randomName(countryCode, gender, [
      hash(`first ${id}`),
      hash(`last ${id}`)
    ]),
    color,
    softColor,
    face: `/images/plus/visitors/${face}.webp`
  }
}

export function VisitorAvatar({
  id,
  online = false,
  size = 'md'
}: {
  id: string
  online?: boolean
  size?: 'sm' | 'md' | 'lg'
}) {
  const { softColor, face } = visitorIdentity(id)
  return (
    <span
      className={classNames('relative shrink-0 inline-block', {
        'size-6': size === 'sm',
        'size-10': size === 'md',
        'size-16': size === 'lg'
      })}
    >
      <img
        alt=""
        src={face}
        draggable={false}
        className="size-full rounded-full"
        style={{ backgroundColor: softColor }}
      />
      {online && (
        <span className="absolute bottom-0 right-0 size-3 rounded-full bg-green-500 ring-2 ring-white dark:ring-gray-900" />
      )}
    </span>
  )
}

export function flag(countryCode: string | null) {
  if (!countryCode || countryCode.length !== 2) return ''
  return String.fromCodePoint(
    ...countryCode
      .toUpperCase()
      .split('')
      .map((c) => 127397 + c.charCodeAt(0))
  )
}

export function formatDuration(seconds: number | null) {
  if (!seconds || seconds < 1) return '0s'
  const h = Math.floor(seconds / 3600)
  const m = Math.floor((seconds % 3600) / 60)
  const s = Math.floor(seconds % 60)
  if (h > 0) return `${h}h ${m}m`
  return m > 0 ? `${m}m ${s}s` : `${s}s`
}

export function timeAgo(seconds: number) {
  if (seconds < 60) return 'just now'
  if (seconds < 3600) return `${Math.floor(seconds / 60)} min ago`
  return `${Math.floor(seconds / 3600)} h ago`
}
