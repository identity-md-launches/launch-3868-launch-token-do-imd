// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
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

    function approve(uint256 ownerSeed, uint256 spenderSeed, uint256 amount) public {
        address owner = _actor(ownerSeed);
        address spender = _actor(spenderSeed);
        vm.prank(owner);
        assertTrue(token.approve(spender, amount));
        modelAllowance[owner][spender] = amount;
    }

    function transferFrom(uint256 ownerSeed, uint256 spenderSeed, uint256 toSeed, uint256 rawAmount) public {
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
        } else {
            assertEq(
                result,
                abi.encodeWithSelector(
                    IERC20Errors.ERC20InsufficientAllowance.selector, spender, approved, amount
                )
            );
        }
    }

    function overspend(uint256 fromSeed, uint256 toSeed, uint256 rawExcess) external {
        address from = _actor(fromSeed);
        address to = _actor(toSeed);
        uint256 balance = modelBalance[from];
        uint256 amount = balance + bound(rawExcess, 1, type(uint256).max - balance);
        vm.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, from, balance, amount)
        );
        vm.prank(from);
        token.transfer(to, amount);
    }

    /// @dev Give a spender enough authority to exceed the balance by one. The failed pull
    /// must leave the entire grant available for an immediate full-balance transfer.
    function approvedOverdraft(uint256 ownerSeed, uint256 spenderSeed, uint256 toSeed, uint8 mode) external {
        uint256 index = ownerSeed % actors.length;
        // At least one actor holds funds. Start at a random actor and find a nonempty account.
        for (uint256 i; i < actors.length; ++i) {
            if (modelBalance[actors[index]] != 0) break;
            index = (index + 1) % actors.length;
        }
        address owner = actors[index];
        address spender = _actor(spenderSeed);
        address to = _actor(toSeed);
        uint256 balance = modelBalance[owner];
        uint256[3] memory limits = [balance + 1, type(uint256).max - 1, type(uint256).max];
        uint256 limit = limits[mode % limits.length];
        approve(index, spenderSeed, limit);

        vm.expectRevert(
            abi.encodeWithSelector(
                IERC20Errors.ERC20InsufficientBalance.selector, owner, balance, balance + 1
            )
        );
        vm.prank(spender);
        token.transferFrom(owner, to, balance + 1);
        assertEq(token.allowance(owner, spender), limit, "failed pull consumed allowance");
        assertEq(token.balanceOf(owner), balance);
        assertEq(token.balanceOf(to), modelBalance[to]);
        transferFrom(index, spenderSeed, toSeed, balance);
    }

    function _actor(uint256 seed) internal view returns (address) {
        return actors[seed % actors.length];
    }
}

/// forge-config: default.invariant.runs = 256
contract DoItForIMDInvariantTest is Test {
    TokenHandler internal handler;
    DoItForIMD internal token;

    function setUp() public {
        handler = new TokenHandler();
        token = handler.token();
        bytes4[] memory selectors = new bytes4[](5);
        selectors[0] = TokenHandler.transfer.selector;
        selectors[1] = TokenHandler.approve.selector;
        selectors[2] = TokenHandler.transferFrom.selector;
        selectors[3] = TokenHandler.overspend.selector;
        selectors[4] = TokenHandler.approvedOverdraft.selector;
        targetSelector(FuzzSelector({addr: address(handler), selectors: selectors}));
        targetContract(address(handler));
    }

    function invariant_LaunchMetadataStaysFixed() public view {
        assertEq(token.name(), "Do It For IMD");
        assertEq(token.symbol(), "DOITFORIMD");
        assertEq(token.decimals(), 18);
        assertEq(token.INITIAL_SUPPLY(), 1_000_000_000 * 1e18);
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

    /// @dev After each random sequence every holder can still move their entire balance
    /// to a fresh recipient and back without a fee, a freeze or an allowance change.
    function afterInvariant() public {
        address recipient = makeAddr("round trip recipient");
        for (uint256 i; i < 4; ++i) {
            address holder = handler.actors(i);
            uint256 amount = handler.modelBalance(holder);
            vm.prank(holder);
            assertTrue(token.transfer(recipient, amount));
            assertEq(token.balanceOf(holder), 0);
            assertEq(token.balanceOf(recipient), amount);
            vm.prank(recipient);
            assertTrue(token.transfer(holder, amount));
            assertEq(token.balanceOf(recipient), 0);
            assertEq(token.balanceOf(holder), amount);
        }
        invariant_FixedSupplyAndBalancesMatchIndependentLedger();
        invariant_OnlyApprovedSpendingChangesAllowances();
    }
}
