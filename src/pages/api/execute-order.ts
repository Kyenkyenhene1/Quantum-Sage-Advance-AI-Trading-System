import type { NextApiRequest, NextApiResponse } from 'next'
import { z } from 'zod'
import { getExecutionIdentity } from '@/lib/auth'
import { initServerSentry } from '@/lib/sentry.server'

const ExecuteOrderSchema = z.object({
  pair: z.string().regex(/^[A-Za-z0-9._-]{3,20}$/),
  direction: z.union([z.literal('Buy'), z.literal('Sell')]),
  entryPrice: z.number().finite().positive(),
  accountBalance: z.number().finite().positive(),
  pipValuePerLot: z.number().finite().positive(),
  stopLossPips: z.number().finite().positive(),
  baseLots: z.number().finite().positive(),
  totalLots: z.number().finite().positive(),
  layers: z.array(z.object({
    index: z.number().int().nonnegative(),
    lots: z.number().finite().positive(),
    stopLossPips: z.number().finite().positive().optional(),
    priceOffsetPips: z.number().finite(),
    riskAmount: z.number().finite().nonnegative(),
  }).strict()).min(1).max(10),
}).strict()

export default async function handler(req: NextApiRequest, res: NextApiResponse) {
  initServerSentry()
  if (req.method !== 'POST') {
    res.setHeader('Allow', 'POST')
    res.status(405).json({ ok: false, error: 'Method not allowed' })
    return
  }

  const identity = getExecutionIdentity(req)
  if (!identity.ok) {
    const configurationError = identity.reason !== 'unauthorized'
    res.status(configurationError ? 503 : 401).json({
      ok: false,
      error: identity.reason === 'account-not-configured'
        ? 'Trading account is not configured'
        : identity.reason === 'execution-auth-not-configured'
          ? 'Execution authentication is not configured'
          : 'Unauthorized',
    })
    return
  }

  const parsed = ExecuteOrderSchema.safeParse(req.body)
  if (!parsed.success) {
    res.status(400).json({ ok: false, error: 'Invalid order request', details: parsed.error.format() })
    return
  }

  res.status(503).json({
    ok: false,
    error: 'Live execution is disabled until broker-trusted account, instrument, and drawdown data are integrated',
    executionEnabled: false,
  })
}
