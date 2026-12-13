// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {QuotaPolicy} from "../src/QuotaPolicy.sol";
import {ISponsor} from "../src/ISponsor.sol";

contract MockRegistry {
    mapping(address => uint256) public locked;
    mapping(address => uint256) public cap;
    mapping(address => uint256) public wdAmount;
    mapping(address => uint256) public wdReady;

    function lock() external payable { locked[msg.sender] += msg.value; }
    function lockFor(address s) external payable { locked[s] += msg.value; }
    function lockedBalanceOf(address s) external view returns (uint256) { return locked[s]; }
    function setMaxGasPrice(uint256 p) external { cap[msg.sender] = p; }
    function maxGasPriceOf(address s) external view returns (uint256) { return cap[s]; }
    function withdraw(uint256 amount) external {
        require(amount == locked[msg.sender], "full exit only");
        locked[msg.sender] = 0;
        wdAmount[msg.sender] = amount;
        wdReady[msg.sender] = block.number + 256;
    }
    function claim() external {
        require(block.number >= wdReady[msg.sender], "too early");
        uint256 a = wdAmount[msg.sender];
        wdAmount[msg.sender] = 0;
        (bool ok,) = msg.sender.call{value: a}("");
        require(ok);
    }
    function withdrawalOf(address s) external view returns (uint256, uint256) {
        return (wdAmount[s], wdReady[s]);
    }
    function getWithdrawDelayBlocks() external pure returns (uint256) { return 256; }
    receive() external payable {}
}

contract QuotaPolicyTest is Test {
    MockRegistry registry;
    QuotaPolicy policy;
    address target = address(0xBEEF);
    bytes4 sel = bytes4(0xa444f5e9);
    address alice = address(0xA11CE);
    address bob = address(0xB0B);

    uint256 constant MAX_GAS = 200_000;
    uint256 constant MAX_UPFRONT = 0.01 ether;

    receive() external payable {}

    function setUp() public {
        registry = new MockRegistry();
        policy = new QuotaPolicy(address(registry), target, sel, MAX_GAS, MAX_UPFRONT);
        policy.grantBudget(alice, 0.005 ether);
    }

    function _ctx(address sender, address to, bytes4 s, uint64 gasLimit, uint256 fee)
        internal
        pure
        returns (ISponsor.PaymentContext memory ctx)
    {
        ISponsor.Call[] memory calls = new ISponsor.Call[](1);
        calls[0] = ISponsor.Call({to: to, value: 0, data: abi.encodePacked(s, uint256(1))});
        ctx = ISponsor.PaymentContext({
            chainId: 688689,
            sender: sender,
            nonce: 0,
            gasLimit: gasLimit,
            maxFeePerGas: fee,
            effectivePriorityFeePerGas: 0,
            calls: calls,
            payerData: ""
        });
    }

    function test_selectorIsAtlantic() public {
        assertEq(ISponsor.willPay.selector, bytes4(0x1e0cf379));
    }

    function test_approvesWithinBudgetAndDebits() public {
        vm.prank(alice);
        bool ok = policy.willPay(_ctx(alice, target, sel, 100_000, 2 gwei));
        assertTrue(ok);
        assertEq(policy.remainingBudgetWei(alice), 0.005 ether - 100_000 * 2 gwei);
    }

    function test_boundaryDeclineWhenBudgetExhausted() public {
        // Spend exactly the budget: 0.005 ether = 200k gas * 25 gwei, capped upfront 0.01 ok
        vm.prank(alice);
        assertTrue(policy.willPay(_ctx(alice, target, sel, 200_000, 25 gwei)));
        assertEq(policy.remainingBudgetWei(alice), 0);
        vm.prank(alice);
        assertFalse(policy.willPay(_ctx(alice, target, sel, 100_000, 2 gwei)));
    }

    function test_boundaryDeclineOneWeiShort() public {
        policy.grantBudget(bob, 100_000 * 2 gwei - 1);
        vm.prank(bob);
        assertFalse(policy.willPay(_ctx(bob, target, sel, 100_000, 2 gwei)));
    }

    function test_spoofDecline() public {
        // bob describes alice as sender -> declined; alice's budget untouched
        vm.prank(bob);
        assertFalse(policy.willPay(_ctx(alice, target, sel, 100_000, 2 gwei)));
        assertEq(policy.remainingBudgetWei(alice), 0.005 ether);
    }

    function test_tamperDeclines() public {
        vm.startPrank(alice);
        assertFalse(policy.willPay(_ctx(alice, address(0xDEAD), sel, 100_000, 2 gwei))); // wrong target
        assertFalse(policy.willPay(_ctx(alice, target, bytes4(0xdeadbeef), 100_000, 2 gwei))); // wrong selector
        assertFalse(policy.willPay(_ctx(alice, target, sel, 200_001, 2 gwei))); // gasLimit griefing
        vm.stopPrank();
    }

    function test_valueAndMultiCallDecline() public {
        ISponsor.PaymentContext memory ctx = _ctx(alice, target, sel, 100_000, 2 gwei);
        ctx.calls[0].value = 1;
        vm.prank(alice);
        assertFalse(policy.willPay(ctx));

        ISponsor.Call[] memory two = new ISponsor.Call[](2);
        two[0] = ctx.calls[0];
        two[0].value = 0;
        two[1] = two[0];
        ctx.calls = two;
        vm.prank(alice);
        assertFalse(policy.willPay(ctx));
    }

    function test_ungrantedDecline() public {
        vm.prank(bob);
        assertFalse(policy.willPay(_ctx(bob, target, sel, 100_000, 2 gwei)));
    }

    function test_regrantDoesNotRestore() public {
        vm.prank(alice);
        assertTrue(policy.willPay(_ctx(alice, target, sel, 100_000, 2 gwei)));
        policy.grantBudget(alice, 1 ether);
        assertEq(policy.remainingBudgetWei(alice), 0.005 ether - 100_000 * 2 gwei);
    }

    function test_pausedDeclines() public {
        policy.setPaused(true);
        vm.prank(alice);
        assertFalse(policy.willPay(_ctx(alice, target, sel, 100_000, 2 gwei)));
    }

    function test_deterministicAcrossTimeAndBlock() public {
        vm.prank(alice);
        assertTrue(policy.willPay(_ctx(alice, target, sel, 100_000, 2 gwei)));
        vm.warp(block.timestamp + 365 days);
        vm.roll(block.number + 1_000_000);
        vm.prank(alice);
        assertTrue(policy.willPay(_ctx(alice, target, sel, 100_000, 2 gwei)));
        assertEq(policy.remainingBudgetWei(alice), 0.005 ether - 2 * (100_000 * 2 gwei));
    }

    function test_lifecycleWrappers() public {
        policy.setMaxGasPrice(10 gwei);
        assertEq(policy.maxGasPrice(), 10 gwei);

        vm.deal(address(this), 1 ether);
        policy.lockFor{value: 0.5 ether}();
        assertEq(policy.lockedBalance(), 0.5 ether);

        policy.withdraw(0.5 ether);
        (uint256 amt, uint256 ready) = policy.withdrawal();
        assertEq(amt, 0.5 ether);
        assertGt(ready, block.number);

        vm.roll(ready);
        policy.claim();
        assertEq(address(policy).balance, 0.5 ether);

        policy.sweep(address(this));
        assertEq(address(policy).balance, 0);
    }

    function test_receiveAndLockBalance() public {
        vm.deal(address(this), 1 ether);
        (bool ok,) = address(policy).call{value: 0.25 ether}("");
        assertTrue(ok);
        policy.lockBalance();
        assertEq(policy.lockedBalance(), 0.25 ether);
    }

    function test_onlyOwnerAdmin() public {
        vm.startPrank(bob);
        vm.expectRevert(QuotaPolicy.OnlyOwner.selector);
        policy.setMaxGasPrice(1);
        vm.expectRevert(QuotaPolicy.OnlyOwner.selector);
        policy.grantBudget(bob, 1 ether);
        vm.expectRevert(QuotaPolicy.OnlyOwner.selector);
        policy.withdraw(0);
        vm.stopPrank();
    }
}
