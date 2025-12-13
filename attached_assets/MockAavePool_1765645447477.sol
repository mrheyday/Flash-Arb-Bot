// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

contract MockAavePool {
    event FlashLoan(address receiver, address asset, uint256 amount, bytes params);
    function flashLoanSimple(address receiverAddress, address asset, uint256 amount, bytes calldata params, uint16) external {
        // call executeOperation on receiver
        (bool ok,) = receiverAddress.call(abi.encodeWithSignature("executeOperation(address,uint256,uint256,address,bytes)", asset, amount, 1, msg.sender, params));
        require(ok, "callback failed");
    }
}
