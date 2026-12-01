"use client"

import dynamic from 'next/dynamic'
import React, { Suspense } from 'react'

const TechnicalIndicatorsCardComponent = dynamic(
  () => import('./TechnicalIndicatorsCard').then(module => module.TechnicalIndicatorsCard),
  { ssr: false },
)

export default function LazyTechnicalIndicatorsCard() {
  return (
    <Suspense fallback={<div className="h-40 w-full bg-slate-800 animate-pulse" />}>
      <TechnicalIndicatorsCardComponent />
    </Suspense>
  )
}
