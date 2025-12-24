// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title AuctionTypesV5
/// @notice The Auction custom data types for V5 with join bid functionality and offchain refund fallback
contract AuctionTypesV5 {
    struct QRData {
        uint256 validUntil;
        string urlString;
    }

    /// @notice The settings type
    /// @param usdcToken The address of the USDC token
    /// @param treasury The DAO treasury
    /// @param createBidReservePrice The reserve price for creating new bids
    /// @param contributeBidReservePrice The reserve price for contributing to existing bids
    /// @param timeBuffer The minimum time to place a bid
    /// @param launched If the first auction has been kicked off
    /// @param scheduledEndTime The scheduled end time for auctions
    /// @param maxExtensionTime The maximum time auctions can be extended beyond scheduled end time
    struct Settings {
        address usdcToken;
        address treasury;
        uint256 createBidReservePrice;
        uint256 contributeBidReservePrice;
        uint256 timeBuffer;
        bool launched;
        uint256 scheduledEndTime;
        uint256 maxExtensionTime;
        QRData qrMetadata;
    }

    /// @notice The bid contribution type for join bids
    /// @param contributor The address of the contributor
    /// @param amount The amount contributed
    /// @param timestamp When the contribution was made
    struct BidContribution {
        address contributor;
        uint256 amount;
        uint256 timestamp;
    }

    /// @notice The bid type for join bid functionality
    /// @param totalAmount The total amount of the bid (including contributions)
    /// @param urlString The URL string for this bid
    /// @param contributions Array of all contributions to this bid
    struct Bid {
        uint256 totalAmount;
        string urlString;
        BidContribution[] contributions;
    }

    /// @notice The auction type with join bid support
    /// @param tokenId auction id to reference
    /// @param highestBid The highest bid (contains all info)
    /// @param startTime The timestamp the auction starts
    /// @param endTime The timestamp the auction ends
    /// @param settled If the auction has been settled
    /// @param bidderNames Mapping of bidder address to their name
    /// @param bids Array of all bids in the auction
    struct Auction {
        uint256 tokenId;
        Bid highestBid;
        uint256 startTime;
        uint256 endTime;
        bool settled;
        mapping(address => string) bidderNames;
        Bid[] bids;
        QRData qrMetadata;
    }

    /// @notice The whitelist type to store authorized settlers
    /// @param settlers A mapping of addresses to their settler status
    struct WhitelistStorage {
        mapping(address => bool) settlers;
    }
}
