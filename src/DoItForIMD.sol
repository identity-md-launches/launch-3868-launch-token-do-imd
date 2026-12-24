// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @title Do It For IMD
/// @notice Fixed-supply, 18-decimal ERC-20 for the IMD swarm's arcade.
/// @dev The launch factory is the immediate deployer and receives the entire supply.
///      No ownership, external mint/burn, transfer restrictions, fees, or upgrade mechanism.
contract DoItForIMD is ERC20 {
    uint256 public constant INITIAL_SUPPLY = 1_000_000_000 * 10 ** 18;

    constructor() ERC20("Do It For IMD", "DOITFORIMD") {
        _mint(msg.sender, INITIAL_SUPPLY);
    }
}
