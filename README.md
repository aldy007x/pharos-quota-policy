# Pharos Quota Policy — Custom `willPay` Policy Contract

A reusable, quota-protected gas-sponsorship policy for the Pharos **Atlantic
Testnet** (chainID 688689), built for the
[Build Gasless on Pharos: Developer Challenge](https://x.com/pharos_network/status/2129639871715451294)
— track: **Custom willPay Policy Contract**.

> **Activate once, run gasless afterwards** — with the quota enforced on-chain.

## What this is

`QuotaPolicy` is a real Atlantic 0x53 payer: it implements
`ISponsor.willPay(PaymentContext)` (selector `0x1e0cf379`) from the starter
kit's `QuotaGuardSponsorTemplate`, deterministically (no `block.timestamp` /
`block.number`, no external calls), with full SponsorRegistry lifecycle
wrappers (`setMaxGasPrice`, `lockFor`, `withdraw`, `claim`, `receive()`).
Deployed on Atlantic at `0xcd3554020e6d2ebb9172978e5c103055977594ab` with a
10 gwei cap set on-chain. It turns "we sponsor your gas" into "we sponsor
your gas **up to a hard, on-chain quota**":

| Protection | How it works |
| --- | --- |
| **One-time activation** | An account must `activate()` exactly once — its single self-paid control transaction. Unactivated accounts are always refused (`NotActivated`). |
| **Per-period quota** | Each account may be sponsored at most `periodCap` per `periodLength` (e.g. 0.02 PROS per day). The period rolls over automatically. |
| **Per-transaction cap** | A single sponsorship may not exceed `perTxCap`, so one expensive call cannot eat the whole period quota. |
| **Target allowlist** | Sponsored calls may only reach owner-allowlisted contracts (`TargetNotAllowed` otherwise). |
| **Function restriction** | A target can be restricted to specific function selectors (`FunctionNotAllowed` otherwise). |
| **On-chain accounting** | The sponsor debits every payment via `recordSpend`, which enforces exactly the same rules as the `willPay` decision and reverts on any refusal — spend history lives in the `Sponsored` events and contract state, fully auditable on [atlantic.pharosscan.xyz](https://atlantic.pharosscan.xyz). |

The policy-decision surface is isolated in
[`src/IQuotaPolicy.sol`](src/IQuotaPolicy.sol) (`willPay` / `recordSpend` /
`remainingQuota`, with a precise `Refusal` reason for every denial), so a
sponsor adapter can integrate without touching the quota engine in
[`src/QuotaPolicy.sol`](src/QuotaPolicy.sol).

## Boundary behaviour (the part that gets proven on-chain)

Quota checks are *inclusive at the edge*: a spend that lands the account
**exactly** on its period cap succeeds; the next wei is refused with
`QuotaExhausted`. `willPay` is a pure view function, so anyone — including a
preflight guard — can check the decision before a transaction is sent, and
`recordSpend` reverts with the same reason when a sponsor tries to debit past
a boundary anyway.

## How the on-chain boundary proofs are produced

With the challenge's assigned accounts (Account A = sponsor side,
Account B = sponsored user) and small demo quota values:

1. **Account B control tx** — Account B calls `activate()` once, paying its
   own gas. This is the "activate once" step.
2. **Boundary proof 1 — inside quota** — the sponsor pays for Account B
   transactions and debits them with `recordSpend` until B's spend sits
   exactly at the period cap; the final in-quota debit succeeds.
3. **Boundary proof 2 — at/beyond quota** — one more sponsored attempt is
   refused: `willPay` returns `QuotaExhausted` and the `recordSpend`
   transaction reverts on-chain, leaving a permanent, explorer-visible proof
   that the quota held.

All transaction hashes are collected in
[`SUBMISSION_PROOF.md`](SUBMISSION_PROOF.md).

## Layout

```
src/IQuotaPolicy.sol   policy-decision interface (the adaptable surface)
src/QuotaPolicy.sol    quota engine: activation, allowlists, caps, accounting
test/QuotaPolicy.t.sol 13 Foundry tests: activation, in-quota spends, exact
                       boundary, per-tx cap, allowlist, selector restriction,
                       period rollover, access control
script/Deploy.s.sol    Atlantic deployment (deployer key via env var only)
```

## Run the tests

```bash
forge test
```

## Deploy (Atlantic Testnet)

```bash
DEPLOYER_PRIVATE_KEY=0x... forge script script/Deploy.s.sol \
  --rpc-url atlantic --broadcast
```

Demo defaults in the deploy script: 1-day periods, 0.02 PROS period cap,
0.005 PROS per-transaction cap — deliberately small so the quota boundary can
be proven with a handful of tiny sponsored spends. Every parameter stays
owner-configurable after deployment (`setQuotaParams`, `setSponsor`,
`setTargetAllowed`, `setSelectorAllowed`, `setSelectorRestricted`).

## Security notes

- This repository contains **no private keys and no `.env` files**; keys are
  supplied only through environment variables at deploy time.
- Testnet only. Amounts are denominated in wei of the native gas token and
  model the *gas cost* a sponsor covers, not token transfers — `QuotaPolicy`
  itself never holds or moves funds; it only decides and accounts.
