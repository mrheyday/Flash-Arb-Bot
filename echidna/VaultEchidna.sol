// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../src/Vault.sol";

contract VaultEchidna is Vault {
    // -------------------------
    // Ghost state
    // -------------------------
    uint256 internal ghostTotal;
    address internal constant ACTOR =
        address(0x1000000000000000000000000000000000000001);

    // -------------------------
    // Controlled entrypoints
    // -------------------------

    function echidna_deposit(uint256 amount) public {
        amount = amount % 10 ether;

        // force a single actor
        (bool ok,) = ACTOR.call{value: amount}("");
        require(ok);

        vm_prank(ACTOR);
        deposit{value: amount}();

        ghostTotal += amount;
    }

    function echidna_withdraw(uint256 amount) public {
        amount = amount % 10 ether;

        vm_prank(ACTOR);
        if (amount <= balances[ACTOR]) {
            withdraw(amount);
            ghostTotal -= amount;
        }
    }

    // -------------------------
    // Invariants
    // -------------------------

    function echidna_accounting_consistent() public view returns (bool) {
        return totalDeposits == ghostTotal;
    }

    function echidna_no_negative_balance() public view returns (bool) {
        return balances[ACTOR] <= ghostTotal;
    }

    function echidna_contract_balance_matches() public view returns (bool) {
        return address(this).balance == totalDeposits;
    }

    // -------------------------
    // Minimal prank helper
    // -------------------------

    function vm_prank(address sender) internal {
        assembly {
            sstore(0xdead, sender)
        }
    }

    receive() external payable {}
}

