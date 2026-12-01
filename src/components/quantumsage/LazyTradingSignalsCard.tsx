"use client"

import dynamic from 'next/dynamic'
import React, { Suspense } from 'react'

const TradingSignalsCardComponent = dynamic(
  () => import('./TradingSignalsCard').then(module => module.TradingSignalsCard),
  { ssr: false },
)

export default function LazyTradingSignalsCard() {
  return (
    <Suspense fallback={<div className="h-40 w-full bg-slate-800 animate-pulse" />}>
      <TradingSignalsCardComponent />
    </Suspense>
  )
}
