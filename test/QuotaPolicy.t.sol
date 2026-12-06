// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {QuotaPolicy} from "../src/QuotaPolicy.sol";
import {IQuotaPolicy} from "../src/IQuotaPolicy.sol";

contract QuotaPolicyTest is Test {
    uint256 internal constant PERIOD = 1 days;
    uint256 internal constant PERIOD_CAP = 1_000;
    uint256 internal constant PER_TX_CAP = 100;

    QuotaPolicy internal policy;
    address internal sponsor = makeAddr("sponsor");
    address internal accountB = makeAddr("accountB");
    address internal stranger = makeAddr("stranger");
    address internal target = makeAddr("target");
    address internal otherTarget = makeAddr("otherTarget");

    function setUp() public {
        policy = new QuotaPolicy(PERIOD, PERIOD_CAP, PER_TX_CAP);
        policy.setSponsor(sponsor);
        policy.setTargetAllowed(target, true);
    }

    // ------------------------------------------------------------ activation
    function test_ActivateOnce() public {
        assertFalse(policy.isActivated(accountB));
        assertEq(policy.remainingQuota(accountB), 0);

        vm.prank(accountB);
        policy.activate();

        assertTrue(policy.isActivated(accountB));
        assertEq(policy.remainingQuota(accountB), PERIOD_CAP);
    }

    function test_ActivateTwiceReverts() public {
        vm.startPrank(accountB);
        policy.activate();
        vm.expectRevert(abi.encodeWithSelector(QuotaPolicy.AlreadyActivated.selector, accountB));
        policy.activate();
        vm.stopPrank();
    }

    function test_UnactivatedIsRefused() public {
        (bool ok, IQuotaPolicy.Refusal reason) = policy.willPay(accountB, target, 10, "");
        assertFalse(ok);
        assertEq(uint256(reason), uint256(IQuotaPolicy.Refusal.NotActivated));

        vm.prank(sponsor);
        vm.expectRevert(
            abi.encodeWithSelector(
                QuotaPolicy.PolicyRefused.selector, IQuotaPolicy.Refusal.NotActivated
            )
        );
        policy.recordSpend(accountB, target, 10, "");
    }

    // ------------------------------------------------------------ happy path
    function test_SpendWithinQuota() public {
        vm.prank(accountB);
        policy.activate();

        vm.startPrank(sponsor);
        policy.recordSpend(accountB, target, 60, "");
        assertEq(policy.remainingQuota(accountB), PERIOD_CAP - 60);

        policy.recordSpend(accountB, target, 40, "");
        assertEq(policy.remainingQuota(accountB), PERIOD_CAP - 100);
        vm.stopPrank();

        (bool ok, IQuotaPolicy.Refusal reason) = policy.willPay(accountB, target, 100, "");
        assertTrue(ok);
        assertEq(uint256(reason), uint256(IQuotaPolicy.Refusal.None));
    }

    // -------------------------------------------------------------- boundary
    function test_SpendExactlyToCapThenRefused() public {
        vm.prank(accountB);
        policy.activate();

        // 10 spends of exactly the per-tx cap land exactly on the period cap:
        // every one of them, including the last, must succeed.
        vm.startPrank(sponsor);
        for (uint256 i = 0; i < PERIOD_CAP / PER_TX_CAP; i++) {
            policy.recordSpend(accountB, target, PER_TX_CAP, "");
        }
        vm.stopPrank();
        assertEq(policy.remainingQuota(accountB), 0);

        // The next single wei crosses the boundary and must be refused.
        (bool ok, IQuotaPolicy.Refusal reason) = policy.willPay(accountB, target, 1, "");
        assertFalse(ok);
        assertEq(uint256(reason), uint256(IQuotaPolicy.Refusal.QuotaExhausted));

        vm.prank(sponsor);
        vm.expectRevert(
            abi.encodeWithSelector(
                QuotaPolicy.PolicyRefused.selector, IQuotaPolicy.Refusal.QuotaExhausted
            )
        );
        policy.recordSpend(accountB, target, 1, "");
    }

    function test_SpendCrossingCapInOneTxRefused() public {
        vm.prank(accountB);
        policy.activate();

        vm.startPrank(sponsor);
        for (uint256 i = 0; i < 9; i++) {
            policy.recordSpend(accountB, target, PER_TX_CAP, ""); // 900 spent, 100 left
        }
        vm.stopPrank();

        // 100 fits exactly; 101 would cross the period cap and is also above the
        // per-tx cap, so the per-tx refusal fires first.
        (bool ok, IQuotaPolicy.Refusal reason) = policy.willPay(accountB, target, 101, "");
        assertFalse(ok);
        assertEq(uint256(reason), uint256(IQuotaPolicy.Refusal.PerTxCapExceeded));
    }

    // -------------------------------------------------------------- per-tx cap
    function test_PerTxCapRefusal() public {
        vm.prank(accountB);
        policy.activate();

        (bool ok, IQuotaPolicy.Refusal reason) = policy.willPay(accountB, target, PER_TX_CAP + 1, "");
        assertFalse(ok);
        assertEq(uint256(reason), uint256(IQuotaPolicy.Refusal.PerTxCapExceeded));

        vm.prank(sponsor);
        vm.expectRevert(
            abi.encodeWithSelector(
                QuotaPolicy.PolicyRefused.selector, IQuotaPolicy.Refusal.PerTxCapExceeded
            )
        );
        policy.recordSpend(accountB, target, PER_TX_CAP + 1, "");
    }

    // -------------------------------------------------------------- allowlist
    function test_NonAllowlistedTargetRefused() public {
        vm.prank(accountB);
        policy.activate();

        (bool ok, IQuotaPolicy.Refusal reason) = policy.willPay(accountB, otherTarget, 10, "");
        assertFalse(ok);
        assertEq(uint256(reason), uint256(IQuotaPolicy.Refusal.TargetNotAllowed));

        vm.prank(sponsor);
        vm.expectRevert(
            abi.encodeWithSelector(
                QuotaPolicy.PolicyRefused.selector, IQuotaPolicy.Refusal.TargetNotAllowed
            )
        );
        policy.recordSpend(accountB, otherTarget, 10, "");
    }

    function test_SelectorRestriction() public {
        vm.prank(accountB);
        policy.activate();

        bytes4 goodSelector = bytes4(0x12345678);
        bytes memory goodCall = abi.encodePacked(goodSelector, uint256(1));
        bytes memory badCall = abi.encodePacked(bytes4(0xdeadbeef), uint256(1));

        policy.setSelectorRestricted(target, true);
        policy.setSelectorAllowed(target, goodSelector, true);

        (bool okGood,) = policy.willPay(accountB, target, 10, goodCall);
        assertTrue(okGood);

        (bool okBad, IQuotaPolicy.Refusal badReason) = policy.willPay(accountB, target, 10, badCall);
        assertFalse(okBad);
        assertEq(uint256(badReason), uint256(IQuotaPolicy.Refusal.FunctionNotAllowed));

        // Empty calldata carries no selector and is refused on a restricted target.
        (bool okEmpty, IQuotaPolicy.Refusal emptyReason) = policy.willPay(accountB, target, 10, "");
        assertFalse(okEmpty);
        assertEq(uint256(emptyReason), uint256(IQuotaPolicy.Refusal.FunctionNotAllowed));
    }

    // ---------------------------------------------------------- period rollover
    function test_PeriodRolloverRestoresQuota() public {
        vm.prank(accountB);
        policy.activate();

        vm.startPrank(sponsor);
        for (uint256 i = 0; i < PERIOD_CAP / PER_TX_CAP; i++) {
            policy.recordSpend(accountB, target, PER_TX_CAP, "");
        }
        vm.stopPrank();
        assertEq(policy.remainingQuota(accountB), 0);

        // One second before the period ends the quota is still exhausted.
        vm.warp(block.timestamp + PERIOD - 1);
        assertEq(policy.remainingQuota(accountB), 0);
        (bool okBefore,) = policy.willPay(accountB, target, 1, "");
        assertFalse(okBefore);

        // After the period fully elapses, the full quota is available again and
        // a new spend starts a fresh period.
        vm.warp(block.timestamp + 1);
        assertEq(policy.remainingQuota(accountB), PERIOD_CAP);
        (bool okAfter,) = policy.willPay(accountB, target, PER_TX_CAP, "");
        assertTrue(okAfter);

        vm.prank(sponsor);
        policy.recordSpend(accountB, target, PER_TX_CAP, "");
        assertEq(policy.remainingQuota(accountB), PERIOD_CAP - PER_TX_CAP);
    }

    // -------------------------------------------------------------- access control
    function test_OnlySponsorCanRecordSpend() public {
        vm.prank(accountB);
        policy.activate();

        vm.prank(stranger);
        vm.expectRevert(QuotaPolicy.NotSponsor.selector);
        policy.recordSpend(accountB, target, 10, "");
    }

    function test_OnlyOwnerCanAdmin() public {
        vm.startPrank(stranger);
        vm.expectRevert(QuotaPolicy.NotOwner.selector);
        policy.setSponsor(stranger);
        vm.expectRevert(QuotaPolicy.NotOwner.selector);
        policy.setTargetAllowed(otherTarget, true);
        vm.expectRevert(QuotaPolicy.NotOwner.selector);
        policy.setQuotaParams(PERIOD, PERIOD_CAP, PER_TX_CAP);
        vm.stopPrank();
    }

    function test_OwnerCanRetuneQuota() public {
        policy.setQuotaParams(7 days, 5_000, 250);
        assertEq(policy.periodLength(), 7 days);
        assertEq(policy.periodCap(), 5_000);
        assertEq(policy.perTxCap(), 250);
    }
}
