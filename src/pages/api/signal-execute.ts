import type { NextApiRequest, NextApiResponse } from 'next'
import { z } from 'zod'
import { computePositionSize, computeAggregateRisk, computeVolatilityAdjustedLots, computePartialExitLevels, LayerConfig } from '@/lib/risk'
import { initServerSentry } from '@/lib/sentry.server'
import { getExecutionIdentity } from '@/lib/auth'

const SignalSchema = z.object({
  pair: z.string().regex(/^[A-Za-z0-9._-]{3,20}$/),
  direction: z.union([z.literal('Buy'), z.literal('Sell')]),
  entryPrice: z.number().finite().positive(),
  accountBalance: z.number().finite().positive(),
  stopLossPips: z.number().finite().positive(),
  pipValuePerLot: z.number().finite().positive(),
  riskPerTradePct: z.number().finite().positive().max(5).optional(),
  confidence: z.number().finite().min(0).max(100),
  confidenceThreshold: z.number().finite().min(0).max(100).optional(),
  autoExecute: z.boolean().optional(),
  currentATR: z.number().finite().positive().optional(),
  layerConfig: z
    .object({
      layers: z.number().int().min(1).max(10).optional(),
      spacingPips: z.number().finite().min(0).optional(),
      scalingFactors: z.array(z.number().finite().positive()).max(10).optional(),
    })
    .optional(),
}).strict()

export default async function handler(req: NextApiRequest, res: NextApiResponse) {
  initServerSentry()
  if (req.method !== 'POST') {
    res.setHeader('Allow', 'POST')
    res.status(405).json({ ok: false, error: 'Method not allowed' })
    return
  }

  const parsed = SignalSchema.safeParse(req.body)
  if (!parsed.success) {
    res.status(400).json({ ok: false, error: 'Invalid request', details: parsed.error.format() })
    return
  }

  const {
    pair,
    direction,
    entryPrice,
    accountBalance,
    stopLossPips,
    pipValuePerLot,
    riskPerTradePct = 1,
    confidence,
    confidenceThreshold = 80,
    autoExecute = false,
    currentATR = 30, // Default ATR baseline
    layerConfig,
  } = parsed.data

  const shouldExecute = autoExecute && confidence >= confidenceThreshold
  if (shouldExecute) {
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
    res.status(503).json({
      ok: false,
      error: 'Live execution is disabled until broker-trusted account, instrument, and drawdown data are integrated',
      executionEnabled: false,
    })
    return
  }

  const cfg: LayerConfig = {
    layers: layerConfig?.layers ?? 5,
    spacingPips: layerConfig?.spacingPips ?? 0,
    scalingFactors: layerConfig?.scalingFactors,
  }

  try {
    // Apply the aggregate-risk ceiling to the final layered position size.
    const maxAggregateRiskPct = Number.parseFloat(process.env.MAX_AGGREGATE_RISK_PCT || '2')
    if (!Number.isFinite(maxAggregateRiskPct) || maxAggregateRiskPct <= 0) {
      res.status(503).json({ ok: false, error: 'Aggregate risk limit is misconfigured' })
      return
    }

    // VOLATILITY-ADJUSTED POSITION SIZING
    let baseLots = computePositionSize({ accountBalance, riskPerTradePct, stopLossPips, pipValuePerLot })
    const adjustedLots = computeVolatilityAdjustedLots(baseLots, currentATR)
    const volatilityAdjustmentRatio = baseLots > 0 ? adjustedLots / baseLots : 0

    baseLots = adjustedLots // Use volatility-adjusted lots for calculations

    let agg = computeAggregateRisk(baseLots, cfg, stopLossPips, pipValuePerLot)
    if (!Number.isFinite(baseLots) || !Number.isFinite(agg.totalRisk)) {
      res.status(400).json({ ok: false, error: 'Order values exceed supported numeric limits' })
      return
    }
    const aggregateRiskLimit = (accountBalance * maxAggregateRiskPct) / 100
    if (agg.totalRisk > aggregateRiskLimit && agg.totalRisk > 0) {
      baseLots *= aggregateRiskLimit / agg.totalRisk
      agg = computeAggregateRisk(baseLots, cfg, stopLossPips, pipValuePerLot)
    }

    // COMPUTE MULTI-TARGET PARTIAL EXIT LEVELS (confidence-aware)
    const partialExits = computePartialExitLevels(stopLossPips, confidence)
    const takeProfitTiers = partialExits.map(exit => ({
      tier: exit.tier,
      takeProfitPips: stopLossPips * exit.riskRewardRatio,
      riskRewardRatio: exit.riskRewardRatio,
      exitPercentage: exit.exitPercentage,
      description: exit.description,
    }))

    const responsePayload: any = {
      ok: true,
      pair,
      direction,
      entryPrice,
      accountBalance,
      pipValuePerLot,
      riskPerTradePct,
      confidence,
      confidenceThreshold,
      autoExecute,
      executionEnabled: false,
      mode: 'proposal-only',
      note: 'Sizing uses caller-supplied values and is not authorized for live execution.',
      baseLots: Number(baseLots.toFixed(4)),
      totalLots: Number(agg.totalLots.toFixed(4)),
      totalRisk: Number(agg.totalRisk.toFixed(2)),
      volatilityAdjustment: {
        currentATR: Number(currentATR.toFixed(2)),
        adjustmentRatio: Number(volatilityAdjustmentRatio.toFixed(2)),
        note: volatilityAdjustmentRatio < 1 ? 'High volatility - reduced position' : volatilityAdjustmentRatio > 1 ? 'Low volatility - increased position' : 'Normal volatility - standard sizing',
      },
      partialExits: takeProfitTiers,
      layers: agg.layers.map((l, i) => ({ index: i, lots: Number(l.lots.toFixed(4)), priceOffsetPips: l.price, riskAmount: Number(l.riskAmount.toFixed(2)) })),
    }

    res.status(200).json(responsePayload)
  } catch (err: any) {
    res.status(500).json({ ok: false, error: 'Internal error' })
  }
}
