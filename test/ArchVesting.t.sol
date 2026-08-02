// SPDX-License-Identifier: LicenseRef-ArchLiquid-Proprietary
pragma solidity 0.8.30;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ArchVesting} from "../src/ArchVesting.sol";
import {MockERC20, MockFeeToken} from "./mocks/Mocks.sol";

contract ArchVestingTest is Test {
    uint256 constant FEE = 0.01 ether;

    address payable treasury;
    ArchVesting vesting;
    MockERC20 token;

    address dev = makeAddr("dev");
    address teamA = makeAddr("teamA");
    address teamB = makeAddr("teamB");

    uint64 start;
    uint64 cliff;
    uint64 end;

    function setUp() public {
        treasury = payable(makeAddr("treasury"));
        vesting = new ArchVesting(FEE, treasury);
        token = new MockERC20("Tok", "TOK");
        token.mint(dev, 1_000_000e18);
        vm.deal(dev, 10 ether);
        vm.prank(dev);
        token.approve(address(vesting), type(uint256).max);

        start = uint64(block.timestamp);
        cliff = start + 90 days;
        end = start + 360 days;
    }

    function _create(uint128 total) internal returns (uint256 id) {
        vm.prank(dev);
        id = vesting.createSchedule{value: FEE}(IERC20(address(token)), teamA, total, cliff, start, end);
    }

    function test_create_takesFee() public {
        _create(360e18);
        assertEq(treasury.balance, FEE);
        assertEq(token.balanceOf(address(vesting)), 360e18);
    }

    function test_nothingBeforeCliff() public {
        uint256 id = _create(360e18);
        vm.warp(cliff - 1);
        assertEq(vesting.releasable(id), 0);
        vm.expectRevert("vesting: nothing to claim");
        vesting.claim(id);
    }

    function test_linearAfterCliff() public {
        uint256 id = _create(360e18);
        // at the cliff (day 90 of 360) a quarter has linearly vested
        vm.warp(cliff);
        assertEq(vesting.releasable(id), 90e18);

        vm.warp(start + 180 days);
        assertEq(vesting.releasable(id), 180e18);

        vesting.claim(id);
        assertEq(token.balanceOf(teamA), 180e18);
        assertEq(vesting.releasable(id), 0);

        // claim goes to the beneficiary no matter who calls
        vm.warp(end);
        vm.prank(makeAddr("stranger"));
        vesting.claim(id);
        assertEq(token.balanceOf(teamA), 360e18);
    }

    function test_fullAmountAtEnd() public {
        uint256 id = _create(360e18);
        vm.warp(end + 1);
        assertEq(vesting.releasable(id), 360e18);
    }

    function test_batchSingleFee() public {
        address[] memory bens = new address[](2);
        bens[0] = teamA;
        bens[1] = teamB;
        uint128[] memory totals = new uint128[](2);
        totals[0] = 100e18;
        totals[1] = 50e18;

        vm.prank(dev);
        uint256 firstId = vesting.createSchedules{value: FEE}(IERC20(address(token)), bens, totals, cliff, start, end);

        assertEq(treasury.balance, FEE);
        assertEq(vesting.scheduleCount(), 2);
        assertEq(vesting.getSchedule(firstId + 1).beneficiary, teamB);
    }

    function test_feeOnTransferTokenReverts() public {
        MockFeeToken feeToken = new MockFeeToken();
        feeToken.mint(dev, 100e18);
        vm.startPrank(dev);
        feeToken.approve(address(vesting), type(uint256).max);
        vm.expectRevert("vesting: fee-on-transfer shortfall");
        vesting.createSchedule{value: FEE}(IERC20(address(feeToken)), teamA, 100e18, cliff, start, end);
        vm.stopPrank();
    }

    function test_invalidWindowsRevert() public {
        vm.startPrank(dev);
        vm.expectRevert("vesting: end before start");
        vesting.createSchedule{value: FEE}(IERC20(address(token)), teamA, 1e18, start, start, start);
        vm.expectRevert("vesting: cliff after end");
        vesting.createSchedule{value: FEE}(IERC20(address(token)), teamA, 1e18, end + 1, start, end);
        vm.stopPrank();
    }
}
