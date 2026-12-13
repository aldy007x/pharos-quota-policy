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

Reusable willPay policy contract: one-time activation, per-account period
quota, per-transaction cap, target/selector allowlists. Boundary behaviour:
a spend landing exactly on the period cap succeeds; the next wei is refused
(`QuotaExhausted`). Foundry tests 13/13 passing — see `test/` and `PROOF.md`.
Track 1 funding requested from the organizers (sponsor deployment follows
funding approval; on-chain requirement met against ChallengeSponsor above).

## Reproduction

```bash
forge test            # 13/13 QuotaPolicy tests
# Step 2 quota exercises (starter kit v0.20.0, own A/B/C keys in .env):
./lab preflight
npm run challenge:01 -- --broadcast
npm run challenge:02 -- --broadcast
./lab proof-pack      # secret scan + boundary summary
```
