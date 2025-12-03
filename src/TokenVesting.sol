// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/// @title TokenVesting
/// @notice Linear token vesting system with cliff + revocation
contract TokenVesting is Ownable {
    /// ------------------------------
    /// ----------- ERRORS -----------
    /// ------------------------------

    error TokenAlreadySet();
    error NotBeneficiary();
    error NoTokensVested();
    error AlreadyRevoked();
    error CliffNotReached();
    error InvalidDuration();
    error ZeroAddress();
    error TokenNotSet();

    /// ------------------------------
    /// ----------- EVENTS -----------
    /// ------------------------------

    event VestingScheduleCreated(
        uint256 indexed scheduleId,
        address indexed beneficiary,
        uint256 amount,
        uint256 startTime,
        uint256 cliffDuration,
        uint256 duration
    );

    event TokensClaimed(uint256 indexed scheduleId, address indexed beneficiary, uint256 amount);
    event VestingRevoked(uint256 indexed scheduleId, uint256 unvestedReturned);

    /// ------------------------------
    /// ----------- STORAGE ----------
    /// ------------------------------

    IERC20 public token;
    bool public tokenSet;

    uint256 public scheduleCount;

    struct VestingSchedule {
        address beneficiary;
        uint256 totalAmount;
        uint256 startTime;
        uint256 cliffDuration;
        uint256 duration;
        uint256 amountClaimed;
        bool revoked;
    }

    mapping(uint256 => VestingSchedule) public schedules;
    mapping(address => uint256[]) public schedulesOf;


    /// ------------------------------
    /// -------- CONSTRUCTOR ---------
    /// ------------------------------

    constructor() Ownable(msg.sender) {}


    /// ------------------------------
    /// --------- FUNCTIONS ----------
    /// ------------------------------

    /// @notice One-time token setter
    function setToken(address tokenAddress) external onlyOwner {
        if (tokenSet) revert TokenAlreadySet();
        if (tokenAddress == address(0)) revert ZeroAddress();

        token = IERC20(tokenAddress);
        tokenSet = true;
    }

    /// @notice Create a new vesting schedule
    function createVestingSchedule(
        address beneficiary,
        uint256 amount,
        uint256 cliffDuration,
        uint256 duration
    ) external onlyOwner returns (uint256 scheduleId) {
        if (!tokenSet) revert TokenNotSet();
        if (beneficiary == address(0)) revert ZeroAddress();
        if (duration == 0) revert InvalidDuration();

        scheduleId = scheduleCount;
        scheduleCount++;

        schedules[scheduleId] = VestingSchedule({
            beneficiary: beneficiary,
            totalAmount: amount,
            startTime: block.timestamp,
            cliffDuration: cliffDuration,
            duration: duration,
            amountClaimed: 0,
            revoked: false
        });

        schedulesOf[beneficiary].push(scheduleId);

        emit VestingScheduleCreated(
            scheduleId,
            beneficiary,
            amount,
            block.timestamp,
            cliffDuration,
            duration
        );
    }

    /// @notice Claim vested tokens
    function claimVestedTokens(uint256 scheduleId) external {
        VestingSchedule storage s = schedules[scheduleId];
        if (msg.sender != s.beneficiary) revert NotBeneficiary();
        if (s.revoked) revert AlreadyRevoked();

        uint256 vested = computeVestedAmount(scheduleId);
        if (vested == 0) revert NoTokensVested();

        uint256 claimable = vested - s.amountClaimed;
        if (claimable == 0) revert NoTokensVested();

        s.amountClaimed += claimable;
        token.transfer(msg.sender, claimable);

        emit TokensClaimed(scheduleId, msg.sender, claimable);
    }

    /// @notice Owner can revoke vesting
    function revokeVesting(uint256 scheduleId) external onlyOwner {
        VestingSchedule storage s = schedules[scheduleId];
        if (s.revoked) revert AlreadyRevoked();

        uint256 vested = computeVestedAmount(scheduleId);
        uint256 unvested = s.totalAmount - vested;

        s.revoked = true;

        // Return unvested tokens to owner
        if (unvested > 0) {
            token.transfer(owner(), unvested);
        }

        emit VestingRevoked(scheduleId, unvested);
    }

    /// @notice Get schedule details
    function getVestingSchedule(uint256 scheduleId) external view returns (VestingSchedule memory) {
        return schedules[scheduleId];
    }

    /// @notice Compute vested amount
    function computeVestedAmount(uint256 scheduleId) public view returns (uint256) {
        VestingSchedule memory s = schedules[scheduleId];

        if (block.timestamp < s.startTime + s.cliffDuration) return 0;
        if (s.revoked) return s.amountClaimed;

        uint256 elapsed = block.timestamp - s.startTime;
        if (elapsed >= s.duration) return s.totalAmount;

        return (s.totalAmount * elapsed) / s.duration;
    }

    /// @notice Compute claimable amount
    function computeClaimableAmount(uint256 scheduleId) external view returns (uint256) {
        uint256 vested = computeVestedAmount(scheduleId);
        return vested - schedules[scheduleId].amountClaimed;
    }
}
