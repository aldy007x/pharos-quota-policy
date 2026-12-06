# SUBMISSION PROOF — Build Gasless on Pharos: Developer Challenge

Track: **Custom willPay Policy Contract**
Network: Pharos Atlantic Testnet (chainID 688689) · Explorer: https://atlantic.pharosscan.xyz

> Fill in every hash as the on-chain phase runs. All links must resolve on
> atlantic.pharosscan.xyz.

## Accounts

- Account A (sponsor side, assigned): _TBD — from the Pharos address pack_
- Account B (sponsored user, assigned): _TBD — from the Pharos address pack_
- Project deployer (throwaway, repo author): 0x96B321c31C38C3aC24480952c587C2938c191CC5

## Contract addresses

| Contract | Address | Deploy tx |
| --- | --- | --- |
| QuotaPolicy | _TBD_ | _TBD_ |

Quota parameters used for the proof run: _TBD (period length / period cap / per-tx cap)_

## Account B control transaction

The one-time, self-paid activation of Account B (`activate()`). After this
transaction, Account B never pays gas again.

- Tx: _TBD_

## Boundary proof 1 — inside quota (sponsorship succeeds up to the exact cap)

Sponsor-paid transactions for Account B, each debited via `recordSpend`,
ending with a spend that lands B **exactly** on the period cap:

| # | Purpose | Tx hash |
| --- | --- | --- |
| 1 | _TBD_ | _TBD_ |
| … | _TBD_ | _TBD_ |
| final | spend landing exactly on the period cap — succeeds | _TBD_ |

## Boundary proof 2 — at / beyond quota (sponsorship refused)

With the period quota exhausted, one further sponsored attempt for Account B
is refused by the policy (`willPay` → `QuotaExhausted`; the `recordSpend`
transaction reverts on-chain):

- Tx: _TBD_

## Local verification

- `forge test` — 13/13 passing (see PROOF.md in the build workspace for the
  recorded run; suites cover activation, in-quota spends, the exact quota
  boundary, per-tx cap refusal, target allowlist refusal, selector
  restriction, period rollover, and access control).
