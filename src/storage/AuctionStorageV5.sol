// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {AuctionTypesV5} from "../types/AuctionTypesV5.sol";

/// @title AuctionStorageV5
/// @notice The Auction storage contract for V5 with join bid functionality and offchain refund fallback
contract AuctionStorageV5 is AuctionTypesV5 {
    /// @notice The auction settings
    Settings public settings;

    /// @notice The state of the current auction
    Auction public auction;

    /// @notice The whitelist of authorized settlers
    WhitelistStorage internal _whitelist;

    /// @notice Current bid index being processed for batch refunds
    uint256 public refundBidIndex;

    /// @notice Current contribution index within the current bid being processed
    uint256 public refundContributionIndex;

    /// @notice Whether all refunds have been processed for the current settled auction
    bool public allRefundsProcessed;
}
