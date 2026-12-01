"use client"

import dynamic from 'next/dynamic'
import React, { Suspense, type ComponentProps } from 'react'
import type { ChartDisplay } from './ChartDisplay'

type Props = ComponentProps<typeof ChartDisplay>

const ChartDisplayComponent = dynamic<Props>(
  () => import('./ChartDisplay').then(module => module.ChartDisplay),
  { ssr: false },
)

export function LazyChartDisplay(props: Props) {
  return (
    <Suspense fallback={<div className="h-48 w-full bg-slate-800 animate-pulse" />}> 
      <ChartDisplayComponent {...props} />
    </Suspense>
  )
}

export default LazyChartDisplay
