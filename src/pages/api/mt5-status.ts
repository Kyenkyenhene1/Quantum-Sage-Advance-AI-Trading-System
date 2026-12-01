import type { NextApiRequest, NextApiResponse } from 'next'
import { z } from 'zod'
import { getExecutionIdentity } from '@/lib/auth'
import { logExecution, readAuditLines } from '@/lib/audit'
import Sentry, { initServerSentry } from '@/lib/sentry.server'

const HeartbeatSchema = z.object({
  connected: z.boolean(),
}).strict()

const HEARTBEAT_TTL_MS = 90_000

export default async function handler(req: NextApiRequest, res: NextApiResponse) {
  initServerSentry()
  if (req.method !== 'GET' && req.method !== 'POST') {
    res.setHeader('Allow', 'GET, POST')
    res.status(405).json({ ok: false, error: 'Method not allowed' })
    return
  }

  if (req.method === 'POST') {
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

    const parsed = HeartbeatSchema.safeParse(req.body)
    if (!parsed.success) {
      res.status(400).json({ ok: false, error: 'Invalid MT5 heartbeat' })
      return
    }

    const receivedAt = new Date().toISOString()
    try {
      const logged = await logExecution({
        timestamp: receivedAt,
        accountId: identity.accountId,
        action: 'mt5-heartbeat',
        status: parsed.data.connected ? 'ok' : 'error',
        payload: { connected: parsed.data.connected },
      })
      if (!logged) {
        res.status(503).json({ ok: false, error: 'Could not persist MT5 status' })
        return
      }

      res.status(201).json({ ok: true, receivedAt })
    } catch (error) {
      Sentry.captureException(error)
      res.status(500).json({ ok: false, error: 'Could not persist MT5 status' })
    }
    return
  }

  const accountId = process.env.TRADING_ACCOUNT_ID?.trim()
  if (!accountId) {
    res.setHeader('Cache-Control', 'no-store')
    res.status(200).json({ ok: true, connected: false })
    return
  }

  try {
    const latestHeartbeat = (await readAuditLines(500))
      .filter(entry =>
        entry.action === 'mt5-heartbeat' &&
        entry.accountId === accountId &&
        typeof entry.payload?.connected === 'boolean',
      )
      .sort((first, second) =>
        Date.parse(second.timestamp || '') - Date.parse(first.timestamp || ''),
      )[0]
    const receivedAt = latestHeartbeat ? Date.parse(latestHeartbeat.timestamp || '') : NaN
    const isRecent = Number.isFinite(receivedAt) &&
      receivedAt <= Date.now() &&
      Date.now() - receivedAt <= HEARTBEAT_TTL_MS

    res.setHeader('Cache-Control', 'no-store')
    res.status(200).json({
      ok: true,
      connected: isRecent && latestHeartbeat?.payload?.connected === true,
    })
  } catch (error) {
    Sentry.captureException(error)
    res.status(503).json({ ok: false, error: 'Could not read MT5 status' })
  }
}
