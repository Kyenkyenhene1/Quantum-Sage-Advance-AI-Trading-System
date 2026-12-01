import { afterEach, describe, expect, it, vi } from 'vitest'
import handler from '../../src/pages/api/mt5-status'
import { getExecutionIdentity } from '@/lib/auth'
import { logExecution, readAuditLines } from '@/lib/audit'

vi.mock('@/lib/auth', () => ({
  getExecutionIdentity: vi.fn(),
}))

vi.mock('@/lib/audit', () => ({
  logExecution: vi.fn(),
  readAuditLines: vi.fn(),
}))

function makeReq(method: string, body?: unknown) {
  return {
    method,
    body,
    headers: {},
    query: {},
    cookies: {},
    socket: { remoteAddress: '127.0.0.1' },
  } as any
}

function makeRes() {
  const headers: Record<string, string> = {}
  const res: any = { statusCode: 200, _body: null, headers }
  res.status = (code: number) => { res.statusCode = code; return res }
  res.json = (value: unknown) => { res._body = value; return res }
  res.setHeader = (key: string, value: string) => { headers[key] = value }
  return res
}

const originalAccountId = process.env.TRADING_ACCOUNT_ID

afterEach(() => {
  vi.clearAllMocks()
  if (originalAccountId === undefined) delete process.env.TRADING_ACCOUNT_ID
  else process.env.TRADING_ACCOUNT_ID = originalAccountId
})

describe('MT5 status endpoint', () => {
  it('requires server authentication for heartbeat writes', async () => {
    vi.mocked(getExecutionIdentity).mockReturnValue({ ok: false, reason: 'unauthorized' })
    const res = makeRes()
    await handler(makeReq('POST', { connected: true }), res)

    expect(res.statusCode).toBe(401)
    expect(logExecution).not.toHaveBeenCalled()
  })

  it('records only the authenticated terminal status', async () => {
    vi.mocked(getExecutionIdentity).mockReturnValue({ ok: true, accountId: 'trusted-account' })
    vi.mocked(logExecution).mockResolvedValue(true)
    const res = makeRes()
    await handler(makeReq('POST', { connected: true }), res)

    expect(res.statusCode).toBe(201)
    expect(logExecution).toHaveBeenCalledWith(expect.objectContaining({
      accountId: 'trusted-account',
      action: 'mt5-heartbeat',
      status: 'ok',
      payload: { connected: true },
    }))
  })

  it('reports connected only for a recent heartbeat from the configured account', async () => {
    process.env.TRADING_ACCOUNT_ID = 'trusted-account'
    vi.mocked(readAuditLines).mockResolvedValue([{
      accountId: 'trusted-account',
      action: 'mt5-heartbeat',
      timestamp: new Date().toISOString(),
      payload: { connected: true },
    }])
    const res = makeRes()
    await handler(makeReq('GET'), res)

    expect(res.statusCode).toBe(200)
    expect(res._body).toEqual({ ok: true, connected: true })
    expect(res.headers['Cache-Control']).toBe('no-store')
  })

  it('reports disconnected when no heartbeat has been received', async () => {
    process.env.TRADING_ACCOUNT_ID = 'trusted-account'
    vi.mocked(readAuditLines).mockResolvedValue([])
    const res = makeRes()
    await handler(makeReq('GET'), res)

    expect(res.statusCode).toBe(200)
    expect(res._body).toEqual({ ok: true, connected: false })
  })

  it('reports disconnected before an account is configured', async () => {
    delete process.env.TRADING_ACCOUNT_ID
    const res = makeRes()
    await handler(makeReq('GET'), res)

    expect(res.statusCode).toBe(200)
    expect(res._body).toEqual({ ok: true, connected: false })
  })

  it('reports disconnected when the most recent heartbeat is stale', async () => {
    process.env.TRADING_ACCOUNT_ID = 'trusted-account'
    vi.mocked(readAuditLines).mockResolvedValue([{
      accountId: 'trusted-account',
      action: 'mt5-heartbeat',
      timestamp: new Date(Date.now() - 120_000).toISOString(),
      payload: { connected: true },
    }])
    const res = makeRes()
    await handler(makeReq('GET'), res)

    expect(res.statusCode).toBe(200)
    expect(res._body).toEqual({ ok: true, connected: false })
  })
})
