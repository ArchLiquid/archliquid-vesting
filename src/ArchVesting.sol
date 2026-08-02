// SPDX-License-Identifier: LicenseRef-ArchLiquid-Proprietary
pragma solidity 0.8.30;

import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {SafeCast} from "@openzeppelin/contracts/utils/math/SafeCast.sol";

/// @title ArchVesting
/// @notice Immutable cliff + linear vesting schedules. Once created, a
///         schedule cannot be revoked, shortened or redirected; the contract
///         has no owner and no admin surface at all. Tokens release linearly
///         between start and end, with nothing claimable before the cliff.
contract ArchVesting is ReentrancyGuard {
    using SafeERC20 for IERC20;
    using SafeCast for uint256;

    struct Schedule {
        address token;
        address beneficiary;
        uint128 total;
        uint128 released;
        uint64 cliff;
        uint64 start;
        uint64 end;
    }

    /// @notice Flat creation fee per schedule, immutable.
    uint256 public immutable FEE;
    address payable public immutable TREASURY;

    Schedule[] private _schedules;

    event ScheduleCreated(
        uint256 indexed id,
        address indexed token,
        address indexed beneficiary,
        uint256 total,
        uint64 cliff,
        uint64 start,
        uint64 end
    );
    event Claimed(uint256 indexed id, address indexed beneficiary, uint256 amount);

    constructor(uint256 fee, address payable treasury) {
        require(treasury != address(0), "vesting: zero treasury");
        FEE = fee;
        TREASURY = treasury;
    }

    function scheduleCount() external view returns (uint256) {
        return _schedules.length;
    }

    function getSchedule(uint256 id) external view returns (Schedule memory) {
        return _schedules[id];
    }

    /// @notice Create one schedule. The fee is per call; batch through
    ///         `createSchedules` to pay it once for a whole allocation table.
    function createSchedule(IERC20 token, address beneficiary, uint128 total, uint64 cliff, uint64 start, uint64 end)
        external
        payable
        nonReentrant
        returns (uint256 id)
    {
        _collectFee();
        id = _create(token, beneficiary, total, cliff, start, end);
    }

    /// @notice Batch creation: one fee, many beneficiaries. Amount actually
    ///         received is measured per transfer so fee-on-transfer tokens
    ///         cannot promise more than they deposited.
    function createSchedules(
        IERC20 token,
        address[] calldata beneficiaries,
        uint128[] calldata totals,
        uint64 cliff,
        uint64 start,
        uint64 end
    ) external payable nonReentrant returns (uint256 firstId) {
        require(beneficiaries.length == totals.length, "vesting: length mismatch");
        require(beneficiaries.length > 0, "vesting: empty batch");
        _collectFee();
        firstId = _schedules.length;
        for (uint256 i = 0; i < beneficiaries.length; i++) {
            _create(token, beneficiaries[i], totals[i], cliff, start, end);
        }
    }

    /// @notice Amount claimable right now for a schedule.
    function releasable(uint256 id) public view returns (uint256) {
        Schedule storage s = _schedules[id];
        return _vestedAmount(s) - s.released;
    }

    function claim(uint256 id) external nonReentrant {
        Schedule storage s = _schedules[id];
        uint256 amount = _vestedAmount(s) - s.released;
        require(amount > 0, "vesting: nothing to claim");

        s.released += amount.toUint128();
        IERC20(s.token).safeTransfer(s.beneficiary, amount);
        emit Claimed(id, s.beneficiary, amount);
    }

    function _create(IERC20 token, address beneficiary, uint128 total, uint64 cliff, uint64 start, uint64 end)
        private
        returns (uint256 id)
    {
        require(beneficiary != address(0), "vesting: zero beneficiary");
        require(total > 0, "vesting: zero total");
        require(end > start, "vesting: end before start");
        require(cliff >= start, "vesting: cliff before start");
        require(cliff <= end, "vesting: cliff after end");
        require(end > block.timestamp, "vesting: already ended");

        uint256 before = token.balanceOf(address(this));
        token.safeTransferFrom(msg.sender, address(this), total);
        uint256 received = token.balanceOf(address(this)) - before;
        require(received == total, "vesting: fee-on-transfer shortfall");

        id = _schedules.length;
        _schedules.push(
            Schedule({
                token: address(token),
                beneficiary: beneficiary,
                total: total,
                released: 0,
                cliff: cliff,
                start: start,
                end: end
            })
        );
        emit ScheduleCreated(id, address(token), beneficiary, total, cliff, start, end);
    }

    function _vestedAmount(Schedule storage s) private view returns (uint256) {
        if (block.timestamp < s.cliff || block.timestamp < s.start) return 0;
        if (block.timestamp >= s.end) return s.total;
        return (uint256(s.total) * (block.timestamp - s.start)) / (s.end - s.start);
    }

    function _collectFee() private {
        require(msg.value == FEE, "vesting: wrong fee");
        if (msg.value > 0) {
            (bool ok,) = TREASURY.call{value: msg.value}("");
            require(ok, "vesting: fee transfer failed");
        }
    }
}
