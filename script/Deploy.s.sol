// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Script} from "forge-std/Script.sol";
import {QuotaPolicy} from "../src/QuotaPolicy.sol";

/// @notice Deploy QuotaPolicy to Pharos Atlantic Testnet (chainID 688689).
/// @dev Usage (deployer key comes from the environment, never from the repo):
///        DEPLOYER_PRIVATE_KEY=0x... forge script script/Deploy.s.sol \
///          --rpc-url atlantic --broadcast
///      Demo quota defaults: 1-day periods, 0.02 PROS period cap, 0.005 PROS
///      per-transaction cap — small on purpose so the quota boundary can be
///      proven on-chain with a handful of tiny sponsored spends. All values
///      remain owner-configurable after deployment.
contract Deploy is Script {
    function run() external returns (QuotaPolicy policy) {
        uint256 deployerKey = vm.envUint("DEPLOYER_PRIVATE_KEY");
        vm.startBroadcast(deployerKey);
        policy = new QuotaPolicy(1 days, 0.02 ether, 0.005 ether);
        vm.stopBroadcast();
    }
}
