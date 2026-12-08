# PROOF — Pharos Gasless Challenge build log (pack-independent phase)

Started: 2026-12-07 (WIB). Track: (a) Custom willPay Policy Contract. Network: Pharos Atlantic Testnet, chainID 688689.

## Atlantic probe (2026-12-07)
- `cast chain-id` / `cast block-number` / `web3_clientVersion` against https://atlantic.dplabs-internal.com: ALL TIMED OUT from the sandbox (no response within per-call timeouts). A raw curl eth_chainId POST also returned empty after 20s.
- Status: RPC liveness NOT confirmed from this sandbox yet. Deploy phase must re-probe (possibly the sandbox egress to dplabs-internal.com is slow/blocked, or the endpoint needs longer timeouts). Local build proceeds regardless.

## Build log
- Project scaffolded at ~/workspace/pharos/project (Foundry, solc 0.8.26, evm shanghai).
  - src/IQuotaPolicy.sol — isolated policy-decision interface (willPay / recordSpend / remainingQuota + Refusal enum), so the real Pharos willPay spec only requires an adapter change when the address pack lands.
  - src/QuotaPolicy.sol — activation registry (activate() / activateFor(), one-time), per-account period quota + per-tx cap, target allowlist + optional per-target selector restriction, sponsor-only recordSpend debiting with inclusive boundary semantics (spend landing exactly on the cap succeeds; next wei reverts PolicyRefused(QuotaExhausted)).
  - test/QuotaPolicy.t.sol — 13 tests.
  - script/Deploy.s.sol — Atlantic deploy, key via DEPLOYER_PRIVATE_KEY env only; demo defaults 1 day / 0.02 PROS period cap / 0.005 PROS per-tx cap.
  - lib/forge-std vendored (incl. ds-test) from the Aevum project's copy.
- Throwaway deployer wallet created, key stored ONLY in .keys/deployer.txt (chmod 600, gitignored). Deployer address: 0x96B321c31C38C3aC24480952c587C2938c191CC5. Aldiyawan's personal wallets were NOT touched.

## Test run (2026-12-07)
`forge build` OK (one harmless lint warning re block.timestamp). `forge test`:
13 passed; 0 failed; 0 skipped — test_ActivateOnce, test_ActivateTwiceReverts, test_UnactivatedIsRefused, test_SpendWithinQuota, test_SpendExactlyToCapThenRefused, test_SpendCrossingCapInOneTxRefused, test_PerTxCapRefusal, test_NonAllowlistedTargetRefused, test_SelectorRestriction, test_PeriodRolloverRestoresQuota, test_OnlySponsorCanRecordSpend, test_OnlyOwnerCanAdmin, test_OwnerCanRetuneQuota.

## Faucet status
- Atlantic RPC is unreachable from this sandbox (timeouts, see probe above), so no on-chain funding/deploy step can run from here yet regardless of faucet.
- No public self-serve web/API faucet for Atlantic was identified in the pack-independent phase; Pharos testnet faucets historically run through the Pharos Discord / community channels, which require Aldiyawan's own Discord account action. BLOCKER for the deploy phase (exact step): (1) re-probe Atlantic RPC reachability from an environment that can reach atlantic.dplabs-internal.com; (2) fund deployer 0x96B321c31C38C3aC24480952c587C2938c191CC5 via the Pharos Discord faucet (his account) or any official Atlantic faucet the address pack names; (3) the assigned Account A/B + willPay spec still come from the address pack.

## Repo
- Public repository: https://github.com/aldy007x/pharos-quota-policy
- Initial public commit: 6d9c3e5b85aae8f93f0d5cf415efd5bbc70d6b7a ("QuotaPolicy: quota-protected gas-sponsorship policy for Pharos Atlantic")
- Tree verified clean at push: no `.keys/`, no `.env`, zero private keys in the repo (submission requirement). The throwaway deployer key exists only in the local `.keys/` directory (mode 600, gitignored).
