'use client'

import { useEffect } from 'react'
import { useRouter } from 'next/navigation'

export default function LocalPreviewLauncher() {
  const router = useRouter()

  useEffect(() => {
    sessionStorage.setItem('quantumsage_preview', 'true')
    sessionStorage.setItem('quantumsage_user', JSON.stringify({
      displayName: 'Local Preview (No Broker)',
      photoURL: '',
    }))
    router.replace('/')
  }, [router])

  return (
    <main className="flex min-h-screen items-center justify-center bg-background text-foreground">
      <p>Opening local preview. Broker and model data are not connected.</p>
    </main>
  )
}
