// Plausible Plus: a friendly name and avatar for a pseudonymous visitor id.
// "Coral Fox" is easier to follow through a list, a journey and the globe than "#7E93".
// The same id always gives the same name. Ids rotate daily, and so do the names.
import React from 'react'
import classNames from 'classnames'

const COLORS: [string, string][] = [
  ['Coral', '#f87171'],
  ['Amber', '#f59e0b'],
  ['Golden', '#eab308'],
  ['Lime', '#84cc16'],
  ['Emerald', '#10b981'],
  ['Teal', '#14b8a6'],
  ['Sky', '#38bdf8'],
  ['Blue', '#3b82f6'],
  ['Indigo', '#6366f1'],
  ['Violet', '#8b5cf6'],
  ['Pink', '#ec4899'],
  ['Rose', '#fb7185'],
  ['Mint', '#6ee7b7'],
  ['Peach', '#fdba74'],
  ['Lilac', '#c4b5fd'],
  ['Silver', '#94a3b8']
]

const ANIMALS: [string, string][] = [
  ['Fox', '🦊'],
  ['Panda', '🐼'],
  ['Koala', '🐨'],
  ['Tiger', '🐯'],
  ['Lion', '🦁'],
  ['Frog', '🐸'],
  ['Penguin', '🐧'],
  ['Owl', '🦉'],
  ['Wolf', '🐺'],
  ['Unicorn', '🦄'],
  ['Bee', '🐝'],
  ['Butterfly', '🦋'],
  ['Turtle', '🐢'],
  ['Octopus', '🐙'],
  ['Crab', '🦀'],
  ['Dolphin', '🐬'],
  ['Whale', '🐳'],
  ['Otter', '🦦'],
  ['Sloth', '🦥'],
  ['Hedgehog', '🦔'],
  ['Badger', '🦡'],
  ['Flamingo', '🦩'],
  ['Parrot', '🦜'],
  ['Swan', '🦢'],
  ['Llama', '🦙'],
  ['Giraffe', '🦒'],
  ['Zebra', '🦓'],
  ['Rabbit', '🐰'],
  ['Bear', '🐻'],
  ['Mouse', '🐭'],
  ['Hamster', '🐹'],
  ['Cat', '🐱'],
  ['Dog', '🐶'],
  ['Raccoon', '🦝'],
  ['Kangaroo', '🦘'],
  ['Peacock', '🦚'],
  ['Lizard', '🦎'],
  ['Snail', '🐌'],
  ['Ladybug', '🐞'],
  ['Squid', '🦑']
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

export function visitorIdentity(id: string) {
  const h = hash(id)
  const [colorName, color] = COLORS[h % COLORS.length]
  const [animalName, emoji] =
    ANIMALS[Math.floor(h / COLORS.length) % ANIMALS.length]
  return { name: `${colorName} ${animalName}`, color, emoji }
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
  const { color, emoji } = visitorIdentity(id)
  return (
    <span
      aria-hidden="true"
      className={classNames(
        'relative shrink-0 inline-flex items-center justify-center rounded-full leading-none select-none',
        {
          'size-6 text-xs': size === 'sm',
          'size-9 text-lg': size === 'md',
          'size-14 text-3xl': size === 'lg'
        }
      )}
      style={{ backgroundColor: `${color}40` }}
    >
      {emoji}
      {online && (
        <span className="absolute -bottom-0.5 -right-0.5 size-3 rounded-full bg-green-500 ring-2 ring-white dark:ring-gray-900" />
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
