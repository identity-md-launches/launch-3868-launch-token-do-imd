// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {DoItForIMD} from "../src/DoItForIMD.sol";
import {WalletGas} from "./helpers/WalletGas.sol";

contract DelegatedPaymentsTest is WalletGas {
    uint256 internal constant SUPPLY = 1_000_000_000 * 1e18;
    DoItForIMD internal token;
    address internal payer = makeAddr("payer");
    address internal spender = makeAddr("spender");
    address internal merchant = makeAddr("merchant");

    function setUp() public {
        token = new DoItForIMD();
    }

    /// @dev The payer approves two installments but starts one minor unit short.
    function testFuzz_FinalInstallmentCanBeRetriedExactlyOnce(uint256 rawTotal, uint256 rawFirst) public {
        uint256 total = bound(rawTotal, 2, SUPPLY);
        uint256 first = bound(rawFirst, 1, total - 1);
        uint256 last = total - first;
        assertTrue(token.transfer(payer, total - 1));
        vm.prank(payer);
        assertTrue(token.approve(spender, total));

        vm.prank(spender);
        assertTrue(token.transferFrom(payer, merchant, first));
        assertEq(token.allowance(payer, spender), last);
        assertEq(token.balanceOf(merchant), first);

        vm.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, payer, last - 1, last)
        );
        vm.prank(spender);
        token.transferFrom(payer, merchant, last);
        assertEq(token.allowance(payer, spender), last);
        assertEq(token.balanceOf(payer), last - 1);
        assertEq(token.balanceOf(merchant), first);

        assertTrue(token.transfer(payer, 1));
        vm.prank(spender);
        assertTrue(token.transferFrom(payer, merchant, last));
        assertEq(token.allowance(payer, spender), 0);
        assertEq(token.balanceOf(payer), 0);
        assertEq(token.balanceOf(merchant), total);
        assertEq(token.balanceOf(spender), 0);

        // A refund restores the balance without restoring the spent authorization.
        vm.prank(merchant);
        assertTrue(token.transfer(payer, total));
        vm.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, spender, 0, last)
        );
        vm.prank(spender);
        token.transferFrom(payer, merchant, last);
        assertEq(token.balanceOf(payer), total);
        assertEq(token.balanceOf(merchant), 0);
        assertEq(token.balanceOf(address(this)), SUPPLY - total);
        assertEq(token.totalSupply(), SUPPLY);
    }

    function test_ReplacingUnlimitedApprovalWithMaxMinusOneMakesItFinite() public {
        assertTrue(token.transfer(payer, SUPPLY));
        vm.prank(payer);
        assertTrue(token.approve(spender, type(uint256).max));
        vm.prank(spender);
        assertTrue(token.transferFrom(payer, merchant, 1));
        assertEq(token.allowance(payer, spender), type(uint256).max);

        uint256 finite = type(uint256).max - 1;
        vm.prank(payer);
        assertTrue(token.approve(spender, finite));
        vm.prank(spender);
        assertTrue(token.transferFrom(payer, merchant, SUPPLY - 1));
        assertEq(token.allowance(payer, spender), finite - (SUPPLY - 1));
        assertEq(token.balanceOf(merchant), SUPPLY);
        assertEq(token.balanceOf(payer), 0);
        assertEq(token.totalSupply(), SUPPLY);
    }

    function test_ApprovalFollowsImmediateCallerEvenWhenOriginIsApproved() public {
        address intermediary = makeAddr("intermediary");
        assertTrue(token.transfer(payer, 1));
        vm.prank(payer);
        assertTrue(token.approve(spender, 1));

        vm.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, intermediary, 0, 1)
        );
        vm.prank(intermediary, spender);
        token.transferFrom(payer, merchant, 1);
        assertEq(token.balanceOf(payer), 1);
        assertEq(token.balanceOf(merchant), 0);
        assertEq(token.allowance(payer, spender), 1);

        vm.prank(spender, intermediary);
        assertTrue(token.transferFrom(payer, merchant, 1));
        assertEq(token.balanceOf(merchant), 1);
        assertEq(token.allowance(payer, spender), 0);
    }

    function test_ZeroPaymentCannotUseZeroRecipientOrConsumeAnApproval() public {
        vm.prank(payer);
        assertTrue(token.approve(spender, 1));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidReceiver.selector, address(0)));
        vm.prank(spender);
        token.transferFrom(payer, address(0), 0);
        assertEq(token.allowance(payer, spender), 1);

        vm.prank(spender);
        assertTrue(token.transferFrom(payer, merchant, 0));
        assertEq(token.allowance(payer, spender), 1);
        assertEq(token.balanceOf(merchant), 0);
        assertEq(token.totalSupply(), SUPPLY);
    }

    function test_DirectAndDelegatedPaymentsAtWalletGas() public {
        uint256 payment = 1 ether + 1;
        assertTrue(token.transfer(payer, payment));
        assertSameAtWalletGas(payer, address(token), abi.encodeCall(token.transfer, (merchant, payment)));
        assertSameAtWalletGas(payer, address(token), abi.encodeCall(token.approve, (spender, payment)));

        // Each comparison restores its snapshot, so grant the allowance for the real pull.
        vm.prank(payer);
        assertTrue(token.approve(spender, payment));
        assertSameAtWalletGas(
            spender, address(token), abi.encodeCall(token.transferFrom, (payer, merchant, payment))
        );
    }
}
