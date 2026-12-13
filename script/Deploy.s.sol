// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.8.20;

import {Script} from "forge-std/Script.sol";
import {QuotaPolicy} from "../src/QuotaPolicy.sol";

/// @notice Deploy QuotaPolicy (Atlantic 0x53 payer) to Pharos Atlantic (688689),
///         set the 10 gwei cap, and grant Account B its budget.
/// @dev Usage (deployer key from environment, never from the repo):
///        DEPLOYER_PRIVATE_KEY=0x... forge script script/Deploy.s.sol \
///          --rpc-url atlantic --broadcast
///      Live deployment: 0xcd3554020e6d2ebb9172978e5c103055977594ab
contract Deploy is Script {
    address constant REGISTRY = 0x6971878d08a820dcd2ac83a879752788ade4f6c5;
    address constant REFERENCE_APP = 0x8C8bd92385A2945b1C9Dc3e6E33b4b24E09c0983;
    bytes4 constant ALLOWED_SELECTOR = bytes4(0xa444f5e9);
    address constant ACCOUNT_B = 0x8DF134e7993C09670b58a858a61637394Fd41f83;

    function run() external returns (QuotaPolicy policy) {
        uint256 deployerKey = vm.envUint("DEPLOYER_PRIVATE_KEY");
        vm.startBroadcast(deployerKey);
        policy = new QuotaPolicy(REGISTRY, REFERENCE_APP, ALLOWED_SELECTOR, 200_000, 0.01 ether);
        policy.setMaxGasPrice(10 gwei);
        policy.grantBudget(ACCOUNT_B, 0.005 ether);
        vm.stopBroadcast();
    }
}
