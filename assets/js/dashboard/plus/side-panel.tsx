// Plausible Plus: panel that slides in from the right (from the bottom on phones).
// The dashboard stays visible behind it, so it is easy to go through a list.
import React, { ReactNode, useEffect, useRef } from 'react'
import { createPortal } from 'react-dom'
import { XMarkIcon } from '@heroicons/react/20/solid'

export function SidePanel({
  label,
  onClose,
  onPrevious,
  onNext,
  children
}: {
  label: string
  onClose: () => void
  onPrevious?: () => void
  onNext?: () => void
  children: ReactNode
}) {
  const ref = useRef<HTMLDivElement>(null)

  useEffect(() => {
    const opener = document.activeElement as HTMLElement | null
    ref.current?.focus()
    const overflow = document.body.style.overflow
    document.body.style.overflow = 'hidden'
    return () => {
      document.body.style.overflow = overflow
      opener?.focus?.()
    }
  }, [])

  useEffect(() => {
    // On window and in the capture phase: the dashboard has its own shortcuts for Escape
    // (clears all filters) and the arrow keys (changes the period), which must not fire.
    const onKey = (event: KeyboardEvent) => {
      const action = {
        Escape: onClose,
        ArrowUp: onPrevious,
        ArrowDown: onNext
      }[event.key]
      if (['Escape', 'ArrowLeft', 'ArrowRight'].includes(event.key) || action) {
        event.stopPropagation()
      }
      if (event.type === 'keydown' && action) {
        event.preventDefault()
        action()
      }
    }
    window.addEventListener('keydown', onKey, true)
    window.addEventListener('keyup', onKey, true)
    return () => {
      window.removeEventListener('keydown', onKey, true)
      window.removeEventListener('keyup', onKey, true)
    }
  }, [onClose, onPrevious, onNext])

  return createPortal(
    <div className="fixed inset-0 z-[60] flex items-end sm:items-stretch justify-end">
      <button
        type="button"
        tabIndex={-1}
        aria-label="Close"
        onClick={onClose}
        className="absolute inset-0 bg-gray-950/30 dark:bg-gray-950/60 cursor-default"
      />
      <div
        ref={ref}
        role="dialog"
        aria-modal="true"
        aria-label={label}
        tabIndex={-1}
        className="relative w-full sm:max-w-lg max-h-[88dvh] sm:max-h-none overflow-y-auto overscroll-contain rounded-t-xl sm:rounded-none bg-white dark:bg-gray-900 shadow-2xl outline-hidden text-gray-900 dark:text-gray-100"
      >
        <button
          type="button"
          aria-label="Close"
          onClick={onClose}
          className="absolute right-4 top-4 z-10 p-1.5 rounded-md text-gray-500 hover:text-gray-900 hover:bg-gray-100 dark:text-gray-400 dark:hover:text-gray-100 dark:hover:bg-gray-800"
        >
          <XMarkIcon className="size-5" />
        </button>
        {children}
      </div>
    </div>,
    document.body
  )
}
