# SUBMISSION PROOF — Build Gasless on Pharos: Developer Challenge

Track: **Track 1 — Custom willPay Policy Contract (QuotaPolicy)**
Network: Pharos Atlantic Testnet (chainID 688689) · Explorer: https://atlantic.pharosscan.xyz
Pack: cohort_08

## Accounts (assigned A/B/C)

- Account A (experiments, ChallengeSponsor budget 0.02 PROS): `0xE56fC7E8A9A4EF374D33a453D48B84992b84d711`
- **Account B (clean success control, budget 0.01 PROS): `0x8DF134e7993C09670b58a858a61637394Fd41f83`**
- Account C (zero quota, rejection checks): `0xD34366720599D725e38133d345455f7233945c72`
- ChallengeSponsor: `0xfa219F1493D5ee63cEbC266327E40F0A299D431B`
- ReferenceApp: `0x8C8bd92385A2945b1C9Dc3e6E33b4b24E09c0983`

## Account B control transaction

Sponsored `run(1)` from Account B — SUCCESS, gas paid by ChallengeSponsor,
sender balance delta 0, quota reserved 0.00053477 PROS
(remaining 0.01 → 0.00946523 PROS):

- Tx: https://atlantic.pharosscan.xyz/tx/0x4d5d70dfb9f7145f5cce59974be330437fa41b4331bccd4beeffa607f3a7898f

## Boundary proof 1 — identity / call isolation (declines)

The same sponsored call is declined for wallets without budget or with a
tampered call; declined transactions are included and the sender pays gas:

- C spoof attempt (zero quota) — REVERTED, sender-paid:
  https://atlantic.pharosscan.xyz/tx/0xea6f675505ee984dca4fd9b2dccadecf1a0d491d6b72a851fabfe00e6a90fef7
- A tamper attempt — REVERTED, sender-paid, A budget intact:
  https://atlantic.pharosscan.xyz/tx/0x3cd595fa9825cf94d6a47a496e5e9812c3b0160fd75d3bc32cd742330b165134

## Boundary proof 2 — approved revert still spends quota

Account A's approved sponsored `run(0)` reverts in the app, yet the sponsor
pays and quota is consumed (A remaining 0.02 → 0.0185 PROS):

- Tx: https://atlantic.pharosscan.xyz/tx/0x1846be2e311da37e7a3bed150d893194699f700205af61b003465dcc8830517e
- Direct willPay probe (self-paid standard tx):
  https://atlantic.pharosscan.xyz/tx/0xbe7ef29f6ff4ede515ef4b55fb2dd9132e70218119b173a422db93fcb6f1c5ab

## QuotaPolicy (the deliverable)

Reusable ISponsor willPay payer (v2 below): per-account wei budgets debited
by upfront reservation, per-transaction caps, (target, selector) allowlists,
full SponsorRegistry lifecycle. Boundary: a reservation landing exactly on
the remaining budget succeeds; 1 wei short is declined. Foundry tests
14/14 passing. Deployed, organiser-audited, funded with 205.002 PROS locked,
and proven live end-to-end — see v2 section below.

## Reproduction

```bash
forge test            # 14/14 QuotaPolicy tests
# Step 2 quota exercises (starter kit v0.20.0, own A/B/C keys in .env):
./lab preflight
npm run challenge:01 -- --broadcast
npm run challenge:02 -- --broadcast
./lab proof-pack      # secret scan + boundary summary
```

## QuotaPolicy v2 — rebuilt on ISponsor / QuotaGuardSponsorTemplate (14 Dec 2026)

After organiser review, QuotaPolicy was rebuilt to act as a real Atlantic 0x53 payer:

1. Implements `ISponsor.willPay(PaymentContext)` (selector `0x1e0cf379`) exactly —
   the custom 4-arg willPay + external recordSpend are gone.
2. Fully deterministic: no `block.timestamp` / `block.number` / `blockhash`, no
   external calls in willPay. Quota is a per-account wei budget debited by the
   upfront reservation `gasLimit * maxFeePerGas`.
3. Full SponsorRegistry lifecycle wrappers: `setMaxGasPrice`, `lockFor`,
   `lockBalance`, `lockedBalance`, `withdraw`, `claim`, `withdrawal`, `receive()`.

Extensions over the template: multiple allowed (target, selector) pairs,
per-transaction upfront-cost cap, batch grants with grant-once semantics.
Tests: 14/14 passing (`forge test`), incl. budget debit, boundary decline at
exhaustion and 1-wei-short, spoof decline, tamper declines, determinism across
time/block warps, and full lifecycle against a mock registry.

### Deployment (Atlantic, chainID 688689)

- **QuotaPolicy: `0xcd3554020e6d2ebb9172978e5c103055977594ab`**
  https://atlantic.pharosscan.xyz/address/0xcd3554020e6d2ebb9172978e5c103055977594ab
- Deploy tx: https://atlantic.pharosscan.xyz/tx/0xfcdf030c99ed68510464e6871dd685c0e31b80759f5c77c63a2f01a2ddde9fc8
- Constructor: registry `0x6971878d08a820dcd2ac83a879752788ade4f6c5`,
  allowed target ReferenceApp `0x8C8bd92385A2945b1C9Dc3e6E33b4b24E09c0983`,
  selector `0xa444f5e9`, maxGasLimitPerTx 200,000, maxUpfrontCostPerTx 0.01 PROS
- `setMaxGasPrice(10 gwei)` tx: https://atlantic.pharosscan.xyz/tx/0x465189f71822566a863b0857744920ed25a451d873d4a0d528a778276b34d20a
  (verified on-chain: `maxGasPrice() == 10000000000`)
- `grantBudget(Account B, 0.005 PROS)` tx: https://atlantic.pharosscan.xyz/tx/0x3cbc4cb4492b40ac6e8236260b42bc33b928074c5af2686271e7707aae224f57
- `lockFor()` 0.002 PROS lifecycle proof tx: https://atlantic.pharosscan.xyz/tx/0xe8f71274ab70d4c50be80c6231609cf8685285a9bc884b15d496e11c04818a6c
  (verified: `lockedBalance() == 0.002 PROS`)

### Organiser audit + funding (14 Dec 2026)

QuotaPolicy (commit 6fc69bf) passed the Pharos team's source and
deployed-bytecode audit. The organisers locked **205.002 PROS** into
SponsorRegistry for this payer at the 10 gwei cap:

- Lock tx: https://atlantic.pharosscan.xyz/tx/0x7bb3b27da1402343b1340a4f28212797e2e66dcb5e517ae53a8d76f82a729edd
- Verified on-chain: `lockedBalanceOf(payer) == 205.002 PROS`,
  `maxGasPriceOf(payer) == 10 gwei`, no withdrawal pending.
- Vault stays locked until judging finishes; remaining PROS then returns
  to the Event Treasury.

### Live sponsored proof through QuotaPolicy itself (14 Dec 2026)

Type-0x53 transactions naming QuotaPolicy as payer, target ReferenceApp
`run(1)`, gasLimit 150,000, maxFeePerGas 10 gwei, previewed with `willPay`
eth_call first (B: true, C: false):

- **Account B control — SUCCESS, paid by QuotaPolicy:** status 1,
  gasUsed 40,645, **sender balance delta 0**, B budget 0.005 → 0.0035 PROS
  (upfront reservation 150,000 × 10 gwei = 0.0015 PROS):
  https://atlantic.pharosscan.xyz/tx/0x0050cd6f83c3bc2504ba9a4f32090ad415c228d984151407a1ca3e28aff92616
- **Account C boundary — DECLINED (zero budget):** status 0, gasUsed 34,586,
  sender paid 0.000034586 PROS, budget unchanged:
  https://atlantic.pharosscan.xyz/tx/0xf53156001fde26f9dbb98a72e10c118a1eb753b1ac2e36c32c371ef998435587
