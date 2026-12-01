"use client"

import dynamic from 'next/dynamic'
import React, { Suspense, type ComponentProps } from 'react'
import type { SystemLogsCard } from './SystemLogsCard'

type Props = ComponentProps<typeof SystemLogsCard>

const SystemLogsCardComponent = dynamic<Props>(
  () => import('./SystemLogsCard').then(module => module.SystemLogsCard),
  { ssr: false },
)

export default function LazySystemLogsCard(props: Props) {
  return (
    <Suspense fallback={<div className="h-32 w-full bg-slate-800 animate-pulse" />}>
      <SystemLogsCardComponent {...props} />
    </Suspense>
  )
}
