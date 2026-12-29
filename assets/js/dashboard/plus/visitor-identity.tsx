// Plausible Plus: a friendly name and face for a pseudonymous visitor id.
// "coral fox" is easier to follow through a list, a journey and the globe than "#7E93".
// The same id always gives the same name and face. Ids rotate daily, and so do they. The
// faces are random and say nothing about the real person.
// Faces: Open Peeps by Pablo Stanley (CC0), /images/plus/visitors/0.webp to 159.webp
import React from 'react'
import classNames from 'classnames'

const FACES = 160

// name, strong color (rings on the globe), soft color (behind the face)
const COLORS: [string, string, string][] = [
  ['coral', '#f87171', '#fcb8b8'],
  ['amber', '#f59e0b', '#fbd08a'],
  ['golden', '#eab308', '#f6dc84'],
  ['lime', '#84cc16', '#c6e88f'],
  ['emerald', '#10b981', '#8fdfc3'],
  ['teal', '#14b8a6', '#8fdfd6'],
  ['sky', '#38bdf8', '#a8e0fb'],
  ['blue', '#3b82f6', '#a9c8fb'],
  ['indigo', '#6366f1', '#bcbdf9'],
  ['violet', '#8b5cf6', '#ceb9fb'],
  ['pink', '#ec4899', '#f7b0d3'],
  ['rose', '#fb7185', '#fdbfc9'],
  ['mint', '#6ee7b7', '#bdf4de'],
  ['peach', '#fdba74', '#fedfbe'],
  ['lilac', '#c4b5fd', '#e2dbfe'],
  ['silver', '#94a3b8', '#cdd4de']
]

const ANIMALS =
  'fox panda koala tiger lion frog penguin owl wolf bee butterfly turtle octopus crab dolphin whale otter sloth hedgehog badger flamingo parrot swan llama giraffe zebra rabbit bear mouse hamster cat dog raccoon kangaroo peacock lizard snail ladybug squid possum guanaco heron lynx moose beaver puffin walrus gecko falcon alpaca bison camel cheetah chipmunk crane donkey elk ferret finch gazelle goose ibex jackal jellyfish lemur lobster magpie marmot meerkat mole narwhal newt okapi ostrich panther pelican platypus porcupine quail robin salmon seahorse seal shrimp sparrow starfish stork tapir toucan wombat yak'.split(
    ' '
  )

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
  const [colorName, color, softColor] = COLORS[h % COLORS.length]
  const animal = ANIMALS[Math.floor(h / COLORS.length) % ANIMALS.length]
  // a second hash, so that not every "coral fox" has the same face
  const face = hash(`face ${id}`) % FACES
  return {
    name: `${colorName} ${animal}`,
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
