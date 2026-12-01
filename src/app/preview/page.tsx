import { notFound } from 'next/navigation'
import LocalPreviewLauncher from './preview-launcher'

export default function PreviewPage() {
  if (process.env.NODE_ENV !== 'development') {
    notFound()
  }

  return <LocalPreviewLauncher />
}
