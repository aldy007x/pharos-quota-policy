# Pharos Quota Policy — Custom `willPay` Policy Contract

A reusable, quota-protected gas-sponsorship payer for the Pharos **Atlantic
Testnet** (chainID 688689), built for the
[Build Gasless on Pharos: Developer Challenge](https://x.com/pharos_network/status/2129639871715451294)
— track: **Custom willPay Policy Contract** (cohort_08).

> **Activate once, run gasless afterwards** — with the quota enforced on-chain.

## Status (14 Dec 2026)

- **Deployed on Atlantic:** [`0xcd3554020e6d2ebb9172978e5c103055977594ab`](https://atlantic.pharosscan.xyz/address/0xcd3554020e6d2ebb9172978e5c103055977594ab), 10 gwei cap set on-chain
- **Organiser audit passed:** source + deployed-bytecode audit by the Pharos team
- **Funded:** 205.002 PROS locked in SponsorRegistry for this payer —
  [lock tx](https://atlantic.pharosscan.xyz/tx/0x7bb3b27da1402343b1340a4f28212797e2e66dcb5e517ae53a8d76f82a729edd)
- **Live end-to-end proof:** Account B sponsored by QuotaPolicy itself, sender
  balance delta 0 — [tx](https://atlantic.pharosscan.xyz/tx/0x0050cd6f83c3bc2504ba9a4f32090ad415c228d984151407a1ca3e28aff92616);
  zero-budget Account C declined, sender-paid —
  [tx](https://atlantic.pharosscan.xyz/tx/0xf53156001fde26f9dbb98a72e10c118a1eb753b1ac2e36c32c371ef998435587)
- **Tests:** 14/14 Foundry tests passing (`forge test`)
- Full evidence: [`SUBMISSION_PROOF.md`](SUBMISSION_PROOF.md)

## What this is

`QuotaPolicy` is a real Atlantic 0x53 payer: it implements
`ISponsor.willPay(PaymentContext)` (selector `0x1e0cf379`) following the
starter kit's `QuotaGuardSponsorTemplate`, fully deterministically (no
`block.timestamp` / `block.number` / `blockhash`, no external calls in
`willPay`), with full SponsorRegistry lifecycle wrappers (`setMaxGasPrice`,
`lockFor`, `lockBalance`, `lockedBalance`, `withdraw`, `claim`,
`withdrawal`, `receive()`).

It turns "we sponsor your gas" into "we sponsor your gas **up to a hard,
on-chain quota**":

| Protection | How it works |
| --- | --- |
| **Per-account budget** | Each account gets a wei budget (`grantBudget` / `grantBudgetBatch`, grant-once: re-grants never restore spent quota). `willPay` debits the upfront reservation `gasLimit × maxFeePerGas` from the sender's own slot; insufficient budget = decline. |
| **Per-transaction caps** | `maxGasLimitPerTx` and `maxUpfrontCostPerTxWei` bound any single sponsorship, so one expensive call cannot eat a whole budget. |
| **Target/selector allowlist** | Sponsored calls may only reach owner-allowlisted `(target, selector)` pairs — multiple pairs supported. |
| **Identity binding** | `ctx.sender` must equal `msg.sender`; spoofed contexts are declined. |
| **Pause switch** | Owner can pause sponsorship instantly (`setPaused`). |
| **Parallelism-safe** | `willPay` writes only the sender's own `remainingBudgetWei` slot — no shared hot slot serialising sponsored transactions. |
| **Lifecycle** | Owner wrappers for the SponsorRegistry: set gas-price cap, lock funds, withdraw/claim after the exit delay, sweep stray balance. |

## Boundary behaviour (proven on-chain)

Quota checks are *inclusive at the edge*: a reservation that lands the
account **exactly** on its remaining budget succeeds; 1 wei short is
declined. Declined sponsored transactions are included with `status = 0`
and charged to the sender; approved ones are paid from the payer's locked
SponsorRegistry balance, sender delta 0 — including when the target call
itself reverts (quota is consumed, per Atlantic semantics).

On-chain evidence, in order:

1. **Step 2 ChallengeSponsor proofs** — Account B control success (delta 0),
   C spoof decline, A tamper decline, approved-revert quota spend.
2. **QuotaPolicy deployment** — deploy, `setMaxGasPrice(10 gwei)`,
   `grantBudget(B, 0.005 PROS)`, `lockFor()` lifecycle proof.
3. **Organiser funding** — audit pass + 205.002 PROS locked for the payer.
4. **Live proof through QuotaPolicy itself** — B sponsored (delta 0, budget
   0.005 → 0.0035 PROS by upfront reservation), C declined sender-paid.

All transaction hashes: [`SUBMISSION_PROOF.md`](SUBMISSION_PROOF.md).

## Layout

```
src/ISponsor.sol        Atlantic ISponsor interface (verbatim from starter kit)
src/QuotaPolicy.sol     the payer: willPay quota engine + lifecycle wrappers
test/QuotaPolicy.t.sol  14 Foundry tests: budget debit, exact boundary,
                        1-wei-short, spoof/tamper declines, determinism,
                        lifecycle vs mock registry, selector assertion
script/Deploy.s.sol     Atlantic deployment (deployer key via env var only)
```

## Run the tests

```bash
forge test   # 14/14
```

## Deploy (Atlantic Testnet)

```bash
DEPLOYER_PRIVATE_KEY=0x... forge script script/Deploy.s.sol \
  --rpc-url atlantic --broadcast
```

Then set the cap before locking (`setMaxGasPrice`, then `lockFor` with
value) — at a 10 gwei cap the registry water level needs ~200 PROS locked
before the payer sponsors anything.

## Security notes

- This repository contains **no private keys and no `.env` files**; keys are
  supplied only through environment variables at deploy time.
- Testnet only. The payer's locked vault stays locked until challenge
  judging finishes; remaining PROS then returns to the Event Treasury.
