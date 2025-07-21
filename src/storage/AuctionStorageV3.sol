// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import { AuctionTypesV3 } from "../types/AuctionTypesV3.sol";

/// @title AuctionStorageV3
/// @author Sailesh
/// @notice The Auction storage contract for V3 with USDC and bidder name support
contract AuctionStorageV3 is AuctionTypesV3 {
    /// @notice The auction settings
    Settings public settings;

    /// @notice The state of the current auction
    Auction public auction;

    /// @notice The whitelist of authorized settlers
    WhitelistStorage internal _whitelist;
} 