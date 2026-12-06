// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title IQuotaPolicy — policy-decision surface for a gas-sponsorship ("willPay") flow.
/// @notice This interface isolates the decision surface a sponsor / paymaster adapter
///         calls before paying gas on behalf of an account. The Pharos willPay system
///         spec ships with the challenge address pack; when it lands, only an adapter
///         implementing this interface needs to change — the quota engine behind it
///         (QuotaPolicy) stays untouched.
interface IQuotaPolicy {
    /// @notice Why a sponsorship request was refused. `None` means "will pay".
    enum Refusal {
        None, // 0 — will pay
        NotActivated, // account never performed its one-time activation
        TargetNotAllowed, // target contract is not on the allowlist
        FunctionNotAllowed, // target is selector-restricted and this function is not allowed
        PerTxCapExceeded, // single sponsorship amount above the per-transaction cap
        QuotaExhausted // current-period quota would be exceeded
    }

    /// @notice Pure policy decision: would the sponsor pay `amount` of gas cost for
    ///         `account` calling `target` with `callData`, right now?
    /// @param account The (already activated) account whose gas would be sponsored.
    /// @param target The contract the account wants to call.
    /// @param amount The gas cost, in wei, the sponsor would cover.
    /// @param callData The call the account wants to make (used for selector checks).
    /// @return ok True when sponsorship is allowed.
    /// @return reason Refusal.None when `ok`, otherwise the precise refusal reason.
    function willPay(address account, address target, uint256 amount, bytes calldata callData)
        external
        view
        returns (bool ok, Refusal reason);

    /// @notice Debit `amount` against `account`'s current-period quota after the
    ///         sponsor has paid. Must enforce exactly the same rules as {willPay}
    ///         and revert when the decision would be a refusal.
    function recordSpend(address account, address target, uint256 amount, bytes calldata callData) external;

    /// @notice Sponsorable quota remaining for `account` in the current period
    ///         (0 for accounts that never activated).
    function remainingQuota(address account) external view returns (uint256);
}
