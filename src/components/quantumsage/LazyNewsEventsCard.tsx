"use client"

import dynamic from 'next/dynamic'
import React, { Suspense } from 'react'

const NewsEventsCardComponent = dynamic(
  () => import('./NewsEventsCard').then(module => module.NewsEventsCard),
  { ssr: false },
)

export default function LazyNewsEventsCard() {
  return (
    <Suspense fallback={<div className="h-40 w-full bg-slate-800 animate-pulse" />}>
      <NewsEventsCardComponent />
    </Suspense>
  )
}
