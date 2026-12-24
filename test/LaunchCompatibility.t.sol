// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {DoItForIMD} from "../src/DoItForIMD.sol";

/// @dev Local factory fixture only; no application contract is part of the launch.
contract TokenFactoryFixture {
    function deploy(bytes32 salt) external returns (DoItForIMD) {
        return new DoItForIMD{salt: salt}();
    }
}

contract LaunchCompatibilityTest is Test {
    uint256 internal constant SUPPLY = 1_000_000_000 * 1e18;
    TokenFactoryFixture internal factory;
    DoItForIMD internal token;
    address internal distributor = makeAddr("distributor");
    address internal poolManager = makeAddr("pool manager");
    address internal claimant = makeAddr("claimant");
    address internal trader = makeAddr("trader");

    function setUp() public {
        factory = new TokenFactoryFixture();
        token = factory.deploy(bytes32(uint256(1)));
    }

    function test_Create2MintsOnlyToFactoryNotTransactionOrigin() public view {
        assertEq(token.balanceOf(address(factory)), SUPPLY);
        assertEq(token.balanceOf(address(this)), 0);
        assertEq(token.balanceOf(tx.origin), 0);
        assertEq(token.balanceOf(address(token)), 0);
        assertEq(token.totalSupply(), SUPPLY);
    }

    function testFuzz_ConstructorAlwaysMintsToImmediateDeployer(address deployer) public {
        vm.assume(deployer != address(0));
        vm.prank(deployer);
        DoItForIMD other = new DoItForIMD();
        assertEq(other.balanceOf(deployer), SUPPLY);
        assertEq(other.totalSupply(), SUPPLY);
    }

    function test_LaunchDistributionClaimsAndTradingTransfersAreExact() public {
        // Tests token movements through the launch roles, not Uniswap pool mathematics.
        uint256 swarmShare = SUPPLY / 10;
        uint256 poolShare = SUPPLY - swarmShare;
        vm.startPrank(address(factory));
        assertTrue(token.transfer(distributor, swarmShare));
        assertTrue(token.transfer(poolManager, poolShare));
        vm.stopPrank();
        assertEq(token.balanceOf(address(factory)), 0);
        assertEq(token.balanceOf(distributor), swarmShare);
        assertEq(token.balanceOf(poolManager), poolShare);

        vm.prank(distributor);
        assertTrue(token.transfer(claimant, swarmShare));
        assertEq(token.balanceOf(distributor), 0);
        assertEq(token.balanceOf(claimant), swarmShare);

        uint256 bought = 123_456 ether;
        vm.prank(poolManager);
        assertTrue(token.transfer(trader, bought));
        assertEq(token.balanceOf(trader), bought);
        assertEq(token.balanceOf(poolManager), poolShare - bought);
        vm.prank(trader);
        assertTrue(token.transfer(poolManager, bought));
        assertEq(token.balanceOf(trader), 0);
        assertEq(token.balanceOf(poolManager), poolShare);
        assertEq(token.totalSupply(), SUPPLY);
    }

    function test_FactoryHasNoImplicitAllowanceOverHolders() public {
        vm.prank(address(factory));
        assertTrue(token.transfer(claimant, 1 ether));
        vm.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, address(factory), 0, 1)
        );
        vm.prank(address(factory));
        token.transferFrom(claimant, address(factory), 1);
        assertEq(token.balanceOf(claimant), 1 ether);
    }

    function test_AdminMintBurnFreezeAndUpgradeCallsAllRevert() public {
        vm.prank(address(factory));
        assertTrue(token.transfer(claimant, 10 ether));
        string[32] memory signatures = [
            "owner()",
            "mint(address,uint256)",
            "mint(uint256)",
            "mint()",
            "issue(uint256)",
            "setMinter(address)",
            "setOwner(address)",
            "transferOwnership(address)",
            "renounceOwnership()",
            "grantRole(bytes32,address)",
            "initialize(address)",
            "upgradeTo(address)",
            "upgradeToAndCall(address,bytes)",
            "pause()",
            "unpause()",
            "blacklist(address)",
            "blocklist(address)",
            "freeze(address)",
            "freezeAccount(address)",
            "setBlacklist(address,bool)",
            "setBlocked(address,bool)",
            "lock(address)",
            "disableTransfers()",
            "setTransfersEnabled(bool)",
            "burn(uint256)",
            "burnFrom(address,uint256)",
            "seize(address)",
            "setFee(uint256)",
            "setTax(uint256)",
            "setName(string)",
            "setSymbol(string)",
            "rescueTokens(address,address,uint256)"
        ];
        address[2] memory callers = [address(factory), trader];
        for (uint256 i; i < callers.length; ++i) {
            for (uint256 j; j < signatures.length; ++j) {
                // Unknown selectors must fail even with trailing calldata; no fallback is allowed.
                vm.prank(callers[i]);
                (bool ok,) = address(token).call(abi.encodeWithSignature(signatures[j], claimant, 1));
                assertFalse(ok, signatures[j]);
                assertEq(token.totalSupply(), SUPPLY, signatures[j]);
                assertEq(token.balanceOf(claimant), 10 ether, signatures[j]);
                assertEq(token.balanceOf(address(factory)), SUPPLY - 10 ether, signatures[j]);
                assertEq(token.balanceOf(trader), 0, signatures[j]);
            }
        }
        assertEq(token.name(), "Do It For IMD");
        assertEq(token.symbol(), "DOITFORIMD");
        vm.prank(claimant);
        assertTrue(token.transfer(trader, 10 ether));
        assertEq(token.balanceOf(trader), 10 ether);
    }

    function test_TimeAndBlockChangesDoNotUnlockMintOrRestrictTransfers() public {
        vm.warp(block.timestamp + 100 * 365 days);
        vm.roll(block.number + 100_000_000);
        vm.prank(address(factory));
        assertTrue(token.transfer(trader, SUPPLY));
        assertEq(token.balanceOf(trader), SUPPLY);
        assertEq(token.totalSupply(), SUPPLY);
    }

    function test_RuntimeFitsDeploymentLimitAndHasNoDangerousOpcodes() public view {
        bytes memory code = address(token).code;
        assertGt(code.length, 0);
        assertLe(code.length, 24_576);
        // Skip PUSH data and unreachable tails, as in the pinned launch floor.
        bool reachable = true;
        for (uint256 i; i < code.length; ++i) {
            uint8 op = uint8(code[i]);
            if (op == 0x5b) reachable = true;
            if (op >= 0x60 && op <= 0x7f) {
                i += op - 0x5f;
                continue;
            }
            if (reachable) {
                assertTrue(op != 0xf4, "DELEGATECALL");
                assertTrue(op != 0xf2, "CALLCODE");
                assertTrue(op != 0xff, "SELFDESTRUCT");
            }
            if (op == 0x00 || op == 0x56 || op == 0xf3 || op == 0xfd || op == 0xfe || op == 0xff) {
                reachable = false;
            }
        }
    }
}
