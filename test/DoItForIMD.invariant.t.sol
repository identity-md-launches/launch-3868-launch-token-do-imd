// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {DoItForIMD} from "../src/DoItForIMD.sol";

/// @dev Independent ledger model across bounded actors; every transfer destination is tracked.
contract TokenHandler is Test {
    DoItForIMD public immutable token;
    address[4] public actors;
    mapping(address => uint256) public modelBalance;
    mapping(address => mapping(address => uint256)) public modelAllowance;

    constructor() {
        token = new DoItForIMD();
        for (uint256 i; i < actors.length; ++i) {
            actors[i] = makeAddr(string.concat("actor ", vm.toString(i)));
        }
        uint256 supply = 1_000_000_000 * 1e18;
        assertTrue(token.transfer(actors[0], supply));
        modelBalance[actors[0]] = supply;
    }

    function transfer(uint256 fromSeed, uint256 toSeed, uint256 rawAmount) external {
        address from = _actor(fromSeed);
        address to = _actor(toSeed);
        uint256 amount = bound(rawAmount, 0, modelBalance[from]);
        vm.prank(from);
        assertTrue(token.transfer(to, amount));
        modelBalance[from] -= amount;
        modelBalance[to] += amount;
    }

    function approve(uint256 ownerSeed, uint256 spenderSeed, uint256 amount) external {
        address owner = _actor(ownerSeed);
        address spender = _actor(spenderSeed);
        vm.prank(owner);
        assertTrue(token.approve(spender, amount));
        modelAllowance[owner][spender] = amount;
    }

    function transferFrom(uint256 ownerSeed, uint256 spenderSeed, uint256 toSeed, uint256 rawAmount)
        external
    {
        address owner = _actor(ownerSeed);
        address spender = _actor(spenderSeed);
        address to = _actor(toSeed);
        uint256 approved = modelAllowance[owner][spender];
        uint256 balance = modelBalance[owner];
        // Includes authorized moves, self-transfers, zero amounts, and allowance failures.
        uint256 amount = bound(rawAmount, 0, balance);
        bool expected = amount <= approved;
        vm.prank(spender);
        (bool ok, bytes memory result) =
            address(token).call(abi.encodeCall(token.transferFrom, (owner, to, amount)));
        assertEq(ok, expected, "authorization differs from independent ledger");
        if (ok) {
            assertTrue(abi.decode(result, (bool)));
            modelBalance[owner] -= amount;
            modelBalance[to] += amount;
            if (approved != type(uint256).max) modelAllowance[owner][spender] -= amount;
        }
    }

    function overspend(uint256 fromSeed, uint256 toSeed, uint256 rawExcess) external {
        address from = _actor(fromSeed);
        address to = _actor(toSeed);
        uint256 balance = modelBalance[from];
        uint256 amount = balance + bound(rawExcess, 1, type(uint256).max - balance);
        vm.prank(from);
        (bool ok,) = address(token).call(abi.encodeCall(token.transfer, (to, amount)));
        assertFalse(ok, "an unbacked transfer succeeded");
    }

    function _actor(uint256 seed) internal view returns (address) {
        return actors[seed % actors.length];
    }
}

contract DoItForIMDInvariantTest is Test {
    TokenHandler internal handler;
    DoItForIMD internal token;

    function setUp() public {
        handler = new TokenHandler();
        token = handler.token();
        bytes4[] memory selectors = new bytes4[](4);
        selectors[0] = TokenHandler.transfer.selector;
        selectors[1] = TokenHandler.approve.selector;
        selectors[2] = TokenHandler.transferFrom.selector;
        selectors[3] = TokenHandler.overspend.selector;
        targetSelector(FuzzSelector({addr: address(handler), selectors: selectors}));
        targetContract(address(handler));
    }

    function invariant_FixedSupplyAndBalancesMatchIndependentLedger() public view {
        uint256 accounted;
        for (uint256 i; i < 4; ++i) {
            address actor = handler.actors(i);
            uint256 actual = token.balanceOf(actor);
            assertEq(actual, handler.modelBalance(actor));
            accounted += actual;
        }
        assertEq(accounted, 1_000_000_000 * 1e18);
        assertEq(token.totalSupply(), accounted);
        assertEq(token.balanceOf(address(0)), 0);
        assertEq(token.balanceOf(address(handler)), 0);
        assertEq(token.balanceOf(address(token)), 0);
    }

    function invariant_OnlyApprovedSpendingChangesAllowances() public view {
        for (uint256 i; i < 4; ++i) {
            for (uint256 j; j < 4; ++j) {
                address owner = handler.actors(i);
                address spender = handler.actors(j);
                assertEq(token.allowance(owner, spender), handler.modelAllowance(owner, spender));
            }
        }
    }
}
