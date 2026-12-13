// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.20;

import {ISponsor, ISponsorRegistry} from "./ISponsor.sol";

/**
 * @title QuotaPolicy — Pharos Atlantic 0x53 sponsor policy (Track 1, cohort_08)
 * @notice Rebuilt on the starter kit's QuotaGuardSponsorTemplate after organiser
 *         review (13 Dec 2026). Implements Atlantic's ISponsor.willPay(PaymentContext)
 *         (selector 0x1e0cf379) exactly, with full SponsorRegistry lifecycle wrappers.
 *
 * Determinism: willPay reads NO block.timestamp / block.number / blockhash and makes
 * NO external calls. Quota is a per-account wei budget decremented by the upfront
 * worst-case reservation (gasLimit * maxFeePerGas); there are no time windows.
 *
 * Parallelism: willPay writes only the sender's own remainingBudgetWei slot.
 * Metering is via events, never a shared counter.
 *
 * Extensions over the template:
 *   - Multiple allowed (target, selector) pairs instead of a single pair.
 *   - Per-transaction upfront-cost cap in addition to the gasLimit cap.
 *   - Batch budget grants (grant-once semantics preserved: re-grants never restore
 *     spent quota).
 */
contract QuotaPolicy is ISponsor {
    ISponsorRegistry public immutable registry;
    address public owner;
    bool public paused;

    uint256 public maxGasLimitPerTx;
    uint256 public maxUpfrontCostPerTxWei;

    /// @notice allowedCall[target][selector]; selector bytes4(0) means any selector for that target.
    mapping(address => mapping(bytes4 => bool)) public allowedCall;

    mapping(address => uint256) public remainingBudgetWei;
    mapping(address => bool) public granted;

    event PolicySponsored(
        address indexed sender,
        address indexed target,
        bytes4 selector,
        uint256 upfrontReservedWei,
        uint256 remainingWei
    );
    event BudgetGranted(address indexed user, uint256 budgetWei);
    event CallAllowed(address indexed target, bytes4 selector, bool allowed);
    event Paused(bool paused);

    error OnlyOwner();
    error ZeroAddress();

    modifier onlyOwner() {
        if (msg.sender != owner) revert OnlyOwner();
        _;
    }

    constructor(
        address _registry,
        address _allowedTarget,
        bytes4 _allowedSelector,
        uint256 _maxGasLimitPerTx,
        uint256 _maxUpfrontCostPerTxWei
    ) {
        if (_registry == address(0) || _allowedTarget == address(0)) revert ZeroAddress();
        registry = ISponsorRegistry(_registry);
        owner = msg.sender;
        maxGasLimitPerTx = _maxGasLimitPerTx;
        maxUpfrontCostPerTxWei = _maxUpfrontCostPerTxWei;
        allowedCall[_allowedTarget][_allowedSelector] = true;
        emit CallAllowed(_allowedTarget, _allowedSelector, true);
    }

    // ------------------------------------------------------------------ admin

    function setAllowedCall(address target, bytes4 selector, bool allowed) external onlyOwner {
        if (target == address(0)) revert ZeroAddress();
        allowedCall[target][selector] = allowed;
        emit CallAllowed(target, selector, allowed);
    }

    function setCaps(uint256 _maxGasLimitPerTx, uint256 _maxUpfrontCostPerTxWei) external onlyOwner {
        maxGasLimitPerTx = _maxGasLimitPerTx;
        maxUpfrontCostPerTxWei = _maxUpfrontCostPerTxWei;
    }

    function setPaused(bool _paused) external onlyOwner {
        paused = _paused;
        emit Paused(_paused);
    }

    /// @notice Grants a budget once per account. Re-running a grant does not restore spent quota.
    function grantBudget(address user, uint256 budgetWei) external onlyOwner {
        _grant(user, budgetWei);
    }

    function grantBudgetBatch(address[] calldata users, uint256 budgetWei) external onlyOwner {
        for (uint256 i = 0; i < users.length; ++i) {
            _grant(users[i], budgetWei);
        }
    }

    function _grant(address user, uint256 budgetWei) internal {
        if (granted[user]) return;
        granted[user] = true;
        remainingBudgetWei[user] = budgetWei;
        emit BudgetGranted(user, budgetWei);
    }

    // ------------------------------------------------- SponsorRegistry lifecycle

    /// @notice Set the gas-price cap before locking funds. Raising it also raises the water level.
    function setMaxGasPrice(uint256 priceWei) external onlyOwner {
        registry.setMaxGasPrice(priceWei);
    }

    function maxGasPrice() external view returns (uint256) {
        return registry.maxGasPriceOf(address(this));
    }

    /// @notice Lock PROS for this payer in the SponsorRegistry.
    function lockFor() external payable onlyOwner {
        registry.lockFor{value: msg.value}(address(this));
    }

    /// @notice Lock any PROS balance already held by this contract.
    function lockBalance() external onlyOwner {
        registry.lockFor{value: address(this).balance}(address(this));
    }

    function lockedBalance() external view returns (uint256) {
        return registry.lockedBalanceOf(address(this));
    }

    /// @notice Begin full exit. `amount` must equal the entire locked balance;
    ///         sponsorship stops while the exit is pending.
    function withdraw(uint256 amount) external onlyOwner {
        registry.withdraw(amount);
    }

    /// @notice Claim the exited balance after the registry withdraw delay.
    ///         Funds land in this contract; sweep with `sweep`.
    function claim() external onlyOwner {
        registry.claim();
    }

    function withdrawal() external view returns (uint256 amount, uint256 readyBlock) {
        return registry.withdrawalOf(address(this));
    }

    function sweep(address to) external onlyOwner {
        if (to == address(0)) revert ZeroAddress();
        (bool ok,) = to.call{value: address(this).balance}("");
        require(ok, "sweep failed");
    }

    receive() external payable {}

    // ------------------------------------------------------------------ policy

    /// @inheritdoc ISponsor
    /// @dev Deterministic: no block.* reads, no external calls. Declines return
    ///      `false` (never revert) so eth_call previews show the decision.
    function willPay(PaymentContext calldata ctx) external override returns (bool) {
        if (paused) return false;

        // The native frame calls as the recovered sender. Direct callers can only debit themselves.
        if (ctx.sender != msg.sender) return false;

        // Single-call, zero-value, (target, selector) allowlist — anti call-tampering.
        if (ctx.calls.length != 1) return false;
        Call calldata c = ctx.calls[0];
        if (c.value != 0 || c.data.length < 4) return false;
        bytes4 sel = bytes4(c.data[:4]);
        if (!allowedCall[c.to][sel] && !allowedCall[c.to][bytes4(0)]) return false;

        // Anti gasLimit griefing: cap the declared gas limit.
        if (ctx.gasLimit > maxGasLimitPerTx) return false;

        // Per-account budget: reserve the upfront worst case gasLimit * maxFeePerGas.
        uint256 upfrontCost = uint256(ctx.gasLimit) * ctx.maxFeePerGas;
        if (upfrontCost > maxUpfrontCostPerTxWei) return false;
        uint256 avail = remainingBudgetWei[msg.sender];
        if (avail == 0 || avail < upfrontCost) return false;

        unchecked {
            remainingBudgetWei[msg.sender] = avail - upfrontCost;
        }

        emit PolicySponsored(msg.sender, c.to, sel, upfrontCost, remainingBudgetWei[msg.sender]);
        return true;
    }
}
