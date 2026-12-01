"use client"

import dynamic from 'next/dynamic'
import React, { Suspense, type ComponentProps } from 'react'
import type { ActiveTradesCard } from './ActiveTradesCard'

type Props = ComponentProps<typeof ActiveTradesCard>

const ActiveTradesCardComponent = dynamic<Props>(
  () => import('./ActiveTradesCard').then(module => module.ActiveTradesCard),
  { ssr: false },
)

export default function LazyActiveTradesCard(props: Props) {
  return (
    <Suspense fallback={<div className="h-48 w-full bg-slate-800 animate-pulse" />}>
      <ActiveTradesCardComponent {...props} />
    </Suspense>
  )
}
