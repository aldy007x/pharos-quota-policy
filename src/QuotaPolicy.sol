// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IQuotaPolicy} from "./IQuotaPolicy.sol";

/// @title QuotaPolicy — quota-protected gas-sponsorship policy (Pharos Atlantic Testnet)
/// @notice Implements the challenge model: "activate once, run gasless afterwards".
///         An account activates exactly once (its one self-paid control transaction);
///         after that a sponsor may cover its gas — but every sponsorship must pass
///         this policy on-chain:
///           1. the account is activated,
///           2. the target contract is allowlisted (optionally restricted to
///              specific function selectors),
///           3. the amount is within the per-transaction cap,
///           4. the amount fits the account's remaining per-period quota.
///         Spend is debited on-chain by {recordSpend}, so quota protection is
///         provable from chain state and the Sponsored event history — including
///         at the boundary: a spend that lands exactly on the cap succeeds, the
///         next wei is refused with Refusal.QuotaExhausted.
contract QuotaPolicy is IQuotaPolicy {
    // ------------------------------------------------------------------ roles
    /// @notice Deployer / admin. Configures quota params, allowlists and the sponsor.
    address public owner;
    /// @notice The only caller allowed to debit spends (the sponsor / paymaster /
    ///         relayer that actually pays the gas).
    address public sponsor;

    // ------------------------------------------------------- quota parameters
    /// @notice Length of one quota period, in seconds (owner-configurable).
    uint256 public periodLength;
    /// @notice Max sponsored amount per account per period, in wei of gas cost.
    uint256 public periodCap;
    /// @notice Max sponsored amount for a single transaction, in wei of gas cost.
    uint256 public perTxCap;

    struct AccountState {
        bool activated;
        uint64 activatedAt;
        uint256 periodStart; // unix timestamp the current quota period started
        uint256 spentInPeriod; // amount debited inside the current period
    }

    mapping(address => AccountState) private _accounts;
    /// @notice Contracts a sponsored account is allowed to call.
    mapping(address => bool) public allowedTarget;
    /// @notice When true for a target, only `allowedSelector` functions may be called.
    mapping(address => bool) public selectorRestricted;
    mapping(address => mapping(bytes4 => bool)) public allowedSelector;

    // ----------------------------------------------------------------- events
    event Activated(address indexed account, uint64 at);
    event Sponsored(address indexed account, address indexed target, uint256 amount, uint256 remainingAfter);
    event SponsorUpdated(address indexed oldSponsor, address indexed newSponsor);
    event QuotaParamsUpdated(uint256 periodLength, uint256 periodCap, uint256 perTxCap);
    event TargetAllowlistUpdated(address indexed target, bool allowed);
    event SelectorAllowlistUpdated(address indexed target, bytes4 indexed selector, bool allowed);
    event SelectorRestrictionUpdated(address indexed target, bool restricted);
    event OwnershipTransferred(address indexed oldOwner, address indexed newOwner);

    // ----------------------------------------------------------------- errors
    error NotOwner();
    error NotSponsor();
    error ZeroAddress();
    error InvalidParams();
    error AlreadyActivated(address account);
    error PolicyRefused(IQuotaPolicy.Refusal reason);

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    constructor(uint256 periodLength_, uint256 periodCap_, uint256 perTxCap_) {
        if (periodLength_ == 0 || perTxCap_ == 0 || perTxCap_ > periodCap_) revert InvalidParams();
        owner = msg.sender;
        periodLength = periodLength_;
        periodCap = periodCap_;
        perTxCap = perTxCap_;
        emit QuotaParamsUpdated(periodLength_, periodCap_, perTxCap_);
    }

    // ------------------------------------------------------------- activation
    /// @notice One-time self-activation. This is the account's single self-paid
    ///         "control" transaction; every later transaction can be sponsored.
    function activate() external {
        _activate(msg.sender);
    }

    /// @notice Owner-assisted activation (e.g. for accounts that cannot self-fund
    ///         even the activation transaction).
    function activateFor(address account) external onlyOwner {
        _activate(account);
    }

    function _activate(address account) internal {
        if (account == address(0)) revert ZeroAddress();
        AccountState storage a = _accounts[account];
        if (a.activated) revert AlreadyActivated(account);
        a.activated = true;
        a.activatedAt = uint64(block.timestamp);
        a.periodStart = block.timestamp;
        a.spentInPeriod = 0;
        emit Activated(account, uint64(block.timestamp));
    }

    function isActivated(address account) external view returns (bool) {
        return _accounts[account].activated;
    }

    function accountState(address account)
        external
        view
        returns (bool activated, uint64 activatedAt, uint256 periodStart, uint256 spentInCurrentPeriod)
    {
        AccountState storage a = _accounts[account];
        return (a.activated, a.activatedAt, a.periodStart, _spentInCurrentPeriod(a));
    }

    // -------------------------------------------------------- policy decision
    /// @inheritdoc IQuotaPolicy
    function willPay(address account, address target, uint256 amount, bytes calldata callData)
        public
        view
        override
        returns (bool ok, IQuotaPolicy.Refusal reason)
    {
        AccountState storage a = _accounts[account];
        if (!a.activated) return (false, IQuotaPolicy.Refusal.NotActivated);
        if (!allowedTarget[target]) return (false, IQuotaPolicy.Refusal.TargetNotAllowed);
        if (selectorRestricted[target]) {
            if (callData.length < 4) return (false, IQuotaPolicy.Refusal.FunctionNotAllowed);
            bytes4 selector = bytes4(callData[:4]);
            if (!allowedSelector[target][selector]) return (false, IQuotaPolicy.Refusal.FunctionNotAllowed);
        }
        if (amount > perTxCap) return (false, IQuotaPolicy.Refusal.PerTxCapExceeded);
        if (_spentInCurrentPeriod(a) + amount > periodCap) return (false, IQuotaPolicy.Refusal.QuotaExhausted);
        return (true, IQuotaPolicy.Refusal.None);
    }

    /// @inheritdoc IQuotaPolicy
    function recordSpend(address account, address target, uint256 amount, bytes calldata callData) external override {
        if (msg.sender != sponsor) revert NotSponsor();
        (bool ok, IQuotaPolicy.Refusal reason) = willPay(account, target, amount, callData);
        if (!ok) revert PolicyRefused(reason);

        AccountState storage a = _accounts[account];
        // Roll into a fresh period when the previous one has fully elapsed.
        if (block.timestamp >= a.periodStart + periodLength) {
            a.periodStart = block.timestamp;
            a.spentInPeriod = 0;
        }
        a.spentInPeriod += amount;
        emit Sponsored(account, target, amount, periodCap - a.spentInPeriod);
    }

    /// @inheritdoc IQuotaPolicy
    function remainingQuota(address account) external view override returns (uint256) {
        AccountState storage a = _accounts[account];
        if (!a.activated) return 0;
        uint256 spent = _spentInCurrentPeriod(a);
        return spent >= periodCap ? 0 : periodCap - spent;
    }

    function _spentInCurrentPeriod(AccountState storage a) internal view returns (uint256) {
        if (!a.activated) return 0;
        if (block.timestamp >= a.periodStart + periodLength) return 0;
        return a.spentInPeriod;
    }

    // ------------------------------------------------------------------ admin
    function setSponsor(address newSponsor) external onlyOwner {
        if (newSponsor == address(0)) revert ZeroAddress();
        emit SponsorUpdated(sponsor, newSponsor);
        sponsor = newSponsor;
    }

    function setQuotaParams(uint256 periodLength_, uint256 periodCap_, uint256 perTxCap_) external onlyOwner {
        if (periodLength_ == 0 || perTxCap_ == 0 || perTxCap_ > periodCap_) revert InvalidParams();
        periodLength = periodLength_;
        periodCap = periodCap_;
        perTxCap = perTxCap_;
        emit QuotaParamsUpdated(periodLength_, periodCap_, perTxCap_);
    }

    function setTargetAllowed(address target, bool allowed) external onlyOwner {
        if (target == address(0)) revert ZeroAddress();
        allowedTarget[target] = allowed;
        emit TargetAllowlistUpdated(target, allowed);
    }

    function setSelectorRestricted(address target, bool restricted) external onlyOwner {
        selectorRestricted[target] = restricted;
        emit SelectorRestrictionUpdated(target, restricted);
    }

    function setSelectorAllowed(address target, bytes4 selector, bool allowed) external onlyOwner {
        allowedSelector[target][selector] = allowed;
        emit SelectorAllowlistUpdated(target, selector, allowed);
    }

    function transferOwnership(address newOwner) external onlyOwner {
        if (newOwner == address(0)) revert ZeroAddress();
        emit OwnershipTransferred(owner, newOwner);
        owner = newOwner;
    }
}
