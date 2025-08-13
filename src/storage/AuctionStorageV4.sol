// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {AuctionTypesV4} from "../types/AuctionTypesV4.sol";

/// @title AuctionStorageV4
/// @notice The Auction storage contract for V4 with join bid functionality
contract AuctionStorageV4 is AuctionTypesV4 {
    /// @notice The auction settings
    Settings public settings;

    /// @notice The state of the current auction
    Auction public auction;

    /// @notice The whitelist of authorized settlers
    WhitelistStorage internal _whitelist;
}
