// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {AuctionStorageV5} from "./storage/AuctionStorageV5.sol";

/// @title QRAuctionV5
contract QRAuctionV5 is Ownable, Pausable, ReentrancyGuard, AuctionStorageV5 {
    /// events -------------------------------.

    /// @notice Emitted when a bid is placed
    /// @param tokenId The Auction token id
    /// @param bidder The address of the bidder
    /// @param amount The amount of USDC tokens
    /// @param extended If the bid extended the auction
    /// @param endTime The end time of the auction
    /// @param urlString bid url data
    /// @param name The name of the bidder
    event AuctionBid(
        uint256 indexed tokenId,
        address indexed bidder,
        uint256 indexed amount,
        bool extended,
        uint256 endTime,
        string urlString,
        string name
    );

    /// @notice Emitted when someone contributes to an existing bid
    /// @param tokenId The Auction token id
    /// @param urlString The URL string of the bid being contributed to
    /// @param contributor The address of the contributor
    /// @param amount The amount contributed
    /// @param totalAmount The total amount of the bid after contribution
    /// @param extended If the contribution extended the auction
    /// @param endTime The end time of the auction
    /// @param name The name of the contributor
    event BidContributionMade(
        uint256 indexed tokenId,
        string urlString,
        address indexed contributor,
        uint256 indexed amount,
        uint256 totalAmount,
        bool extended,
        uint256 endTime,
        string name
    );

    /// @notice Emitted when an auction is settled
    /// @param tokenId The Auction token id
    /// @param winningBid The winning bid with all information
    event AuctionSettled(uint256 indexed tokenId, Bid winningBid);

    /// @notice Emitted when an auction is created
    /// @param tokenId TThe Auction token id
    /// @param startTime The start time of the created auction
    /// @param endTime The end time of the created auction
    event AuctionCreated(
        uint256 indexed tokenId,
        uint256 indexed startTime,
        uint256 indexed endTime
    );

    /// @notice Emitted when the create bid reserve price is updated
    /// @param createBidReservePrice The new create bid reserve price
    event CreateBidReservePriceUpdated(uint256 createBidReservePrice);

    /// @notice Emitted when the contribute bid reserve price is updated
    /// @param contributeBidReservePrice The new contribute bid reserve price
    event ContributeBidReservePriceUpdated(uint256 contributeBidReservePrice);

    /// @notice Emitted when the time buffer is updated
    /// @param timeBuffer The new time buffer
    event TimeBufferUpdated(uint256 timeBuffer);

    /// @notice Emitted when the maximum extension time is updated
    /// @param maxExtensionTime The new maximum extension time
    event MaxExtensionTimeUpdated(uint256 maxExtensionTime);

    /// @notice Emitted when a refund fails
    /// @param to The address that should receive the refund
    /// @param amount The amount of USDC tokens that failed to transfer
    /// @param reason Why the refund failed
    event RefundFailed(
        address indexed to,
        uint256 indexed amount,
        string reason
    );

    /// @notice Emitted when a settler is added or removed from the whitelist
    /// @param settler The address of the settler
    /// @param status Whether the settler is added or removed
    event SettlerWhitelistUpdated(address indexed settler, bool indexed status);

    /// @notice Emitted when an admin manually overrides the auction winner
    /// @param tokenId The token ID of the auction
    /// @param originalWinner The original winning bid
    /// @param newWinner The new winning bid
    /// @param refunded Whether the original winner was refunded
    event AuctionWinnerOverridden(
        uint256 indexed tokenId,
        Bid originalWinner,
        Bid newWinner,
        bool indexed refunded
    );

    /// @notice Emitted when the owner withdraws tokens via the emergency escape hatch
    /// @param token The ERC20 token address withdrawn
    /// @param to The recipient address
    /// @param amount The amount withdrawn
    event EmergencyWithdrawal(
        address indexed token,
        address indexed to,
        uint256 indexed amount
    );

    /// @notice Emitted when all refunds have been processed for an auction
    /// @param tokenId The token ID of the auction
    event AllRefundsProcessed(uint256 indexed tokenId);

    /// errors --------------------------------.

    /// @dev Reverts if a bid is placed for the wrong token
    error INVALID_TOKEN_ID();

    /// @dev Reverts if a bid is placed for an auction thats over
    error AUCTION_OVER();

    /// @dev Reverts if a bid does not meet the reserve price
    error RESERVE_PRICE_NOT_MET();

    /// @dev Reverts if a bid is placed for an auction that hasn't started
    error AUCTION_NOT_STARTED();

    /// @dev Reverts if attempting to settle an active auction
    error AUCTION_ACTIVE();

    /// @dev Reverts if attempting to settle an auction that was already settled
    error AUCTION_SETTLED();

    /// @dev Thrown if the USDC token transfer fails
    error USDC_TOKEN_TRANSFER_FAILED();

    /// @dev Thrown if the auction creation failed
    error AUCTION_CREATE_FAILED_TO_LAUNCH();

    /// @dev Thrown if the caller is not in the settler whitelist
    error NOT_WHITELISTED_SETTLER();

    /// @dev Reverts if trying to contribute to a non-existent bid
    error BID_NOT_FOUND();

    /// @dev Reverts if URL already has a bid
    error URL_ALREADY_HAS_BID();

    /// @dev Reverts if trying to process refunds when auction is not settled
    error AUCTION_NOT_SETTLED();

    /// @dev Reverts if trying to process refunds when they are already processed
    error REFUNDS_ALREADY_PROCESSED();

    /// @dev Reverts if trying to create new auction before refunds are processed
    error REFUNDS_NOT_PROCESSED();

    /// constants ----------------------------------.

    /// @notice 24 hours in seconds
    uint256 private constant DAY_IN_SECONDS = 24 hours;

    /// immutables ----------------------------------.

    /// @notice Iniital time buffer for auction bids
    uint256 private immutable INITIAL_TIME_BUFFER = 5 minutes;

    /// @notice Initial maximum extension time
    uint256 private immutable INITIAL_MAX_EXTENSION_TIME = 3 hours;

    /// constructor ------------------------------.
    constructor(
        address _usdcToken,
        address _treasury,
        uint256 _createBidReservePrice,
        uint256 _contributeBidReservePrice,
        uint256 _scheduledEndTime,
        string memory _urlString,
        uint256 _validUntil,
        uint256 _tokenId
    ) Ownable(msg.sender) {
        settings.usdcToken = _usdcToken;

        // Store the auction house settings
        settings.treasury = _treasury;
        settings.createBidReservePrice = _createBidReservePrice;
        settings.contributeBidReservePrice = _contributeBidReservePrice;
        settings.timeBuffer = INITIAL_TIME_BUFFER;
        settings.maxExtensionTime = INITIAL_MAX_EXTENSION_TIME;
        settings.launched = false;
        settings.scheduledEndTime = _scheduledEndTime;

        settings.qrMetadata.urlString = _urlString;
        settings.qrMetadata.validUntil = _validUntil;

        auction.tokenId = _tokenId;

        // Add owner to whitelist by default
        _whitelist.settlers[msg.sender] = true;
        emit SettlerWhitelistUpdated(msg.sender, true);

        _pause();
    }

    /// @dev Settles the current auction
    function _settleAuction() private {
        // Get a copy of the current auction
        Auction storage _auction = auction;

        // Ensure the auction wasn't already settled
        if (auction.settled) revert AUCTION_SETTLED();

        // Ensure the auction had started
        if (_auction.startTime == 0) revert AUCTION_NOT_STARTED();

        // Ensure the auction is over
        if (block.timestamp < _auction.endTime) revert AUCTION_ACTIVE();

        // Mark the auction as settled
        auction.settled = true;

        // Update scheduled end time to next day
        settings.scheduledEndTime += DAY_IN_SECONDS;

        // If a bid was placed:
        if (
            keccak256(bytes(_auction.highestBid.urlString)) !=
            keccak256(bytes("0x"))
        ) {
            // Cache the amount of the highest bid
            uint256 highestBid = _auction.highestBid.totalAmount;

            if (highestBid > 0) {
                // Check if enough tokens before transfer
                IERC20 usdcTokenContract = IERC20(settings.usdcToken);
                uint256 balance = usdcTokenContract.balanceOf(address(this));
                if (balance >= highestBid) {
                    _handleTreasuryTransfer(highestBid);
                }
            }

            settings.qrMetadata.validUntil = settings.scheduledEndTime;
            settings.qrMetadata.urlString = _auction.qrMetadata.urlString;
        } else {
            // resort to default QR metadata
            settings.qrMetadata.validUntil = 0;
            settings.qrMetadata.urlString = "0x";
        }

        // Refund all losing bids
        _refundAllLosingBids();

        emit AuctionSettled(_auction.tokenId, _auction.highestBid);
    }

    /// @dev Refunds all losing bids
    function _refundAllLosingBids() private {
        for (uint256 i = 0; i < auction.bids.length; i++) {
            Bid storage bid = auction.bids[i];

            // Skip the winning bid
            if (
                keccak256(bytes(bid.urlString)) ==
                keccak256(bytes(auction.highestBid.urlString)) &&
                bid.totalAmount == auction.highestBid.totalAmount
            ) {
                continue;
            }

            // Refund all contributors (including the bidder)
            for (uint256 j = 0; j < bid.contributions.length; j++) {
                BidContribution storage contribution = bid.contributions[j];
                _refundBidder(contribution.contributor, contribution.amount);
            }
        }
    }

    /// @dev Creates an auction for the next token
    function _createAuction() private returns (bool) {
        // Get the next token available for bidding
        // Store the token id
        auction.tokenId += 1;

        // Cache the current timestamp
        uint256 startTime = block.timestamp;

        // Store the auction start and end time
        auction.startTime = startTime;
        auction.endTime = settings.scheduledEndTime;

        // Reset data from the previous auction
        auction.highestBid.totalAmount = 0;
        auction.highestBid.urlString = "0x";
        delete auction.highestBid.contributions;
        auction.settled = false;
        auction.qrMetadata.validUntil =
            settings.scheduledEndTime +
            DAY_IN_SECONDS;
        auction.qrMetadata.urlString = "0x";

        // Clear bids for the new auction
        delete auction.bids;

        // Reset refund tracking for the new auction
        refundBidIndex = 0;
        refundContributionIndex = 0;
        allRefundsProcessed = false;

        emit AuctionCreated(
            auction.tokenId,
            startTime,
            settings.scheduledEndTime
        );
        return true;
    }

    /// @notice Settles the current auction and creates a new one
    /// @dev Only whitelisted settlers can call this function
    function settleCurrentAndCreateNewAuction()
        external
        nonReentrant
        whenNotPaused
    {
        // Check if caller is in whitelist
        if (!_whitelist.settlers[msg.sender]) revert NOT_WHITELISTED_SETTLER();

        _settleAuction();
        _createAuction();
    }

    /// @notice Creates a bid for the current token
    /// @param _tokenId The token id for auction
    /// @param _urlString data to store
    /// @param _name The name of the bidder
    function createBid(
        uint256 _tokenId,
        string memory _urlString,
        string memory _name
    ) external nonReentrant {
        if (auction.tokenId != _tokenId) revert INVALID_TOKEN_ID();
        if (auction.settled) revert AUCTION_SETTLED();
        if (block.timestamp >= auction.endTime) revert AUCTION_OVER();

        // Check if URL already has a bid
        for (uint256 i = 0; i < auction.bids.length; i++) {
            if (
                keccak256(bytes(auction.bids[i].urlString)) ==
                keccak256(bytes(_urlString))
            ) {
                revert URL_ALREADY_HAS_BID();
            }
        }

        // Check the allowance and balance
        IERC20 usdcTokenContract = IERC20(settings.usdcToken);
        uint256 bidAmount = usdcTokenContract.allowance(
            msg.sender,
            address(this)
        );
        uint256 balance = usdcTokenContract.balanceOf(msg.sender);

        // The bid amount is the minimum of allowance and balance
        bidAmount = bidAmount < balance ? bidAmount : balance;

        // Check if the bid meets the create bid reserve price
        if (bidAmount < settings.createBidReservePrice)
            revert RESERVE_PRICE_NOT_MET();

        // Transfer USDC tokens to this contract BEFORE updating auction state
        // This ensures funds are received before updating the state
        if (
            !usdcTokenContract.transferFrom(
                msg.sender,
                address(this),
                bidAmount
            )
        ) revert USDC_TOKEN_TRANSFER_FAILED();

        // Store the bidder's name
        auction.bidderNames[msg.sender] = _name;

        // Create new bid
        BidContribution[] memory contributions = new BidContribution[](1);
        contributions[0] = BidContribution({
            contributor: msg.sender,
            amount: bidAmount,
            timestamp: block.timestamp
        });

        // Add the new bid
        auction.bids.push(
            Bid({
                totalAmount: bidAmount,
                urlString: _urlString,
                contributions: contributions
            })
        );

        // Update auction state if this bid becomes the highest
        bool extend = false;
        if (bidAmount > auction.highestBid.totalAmount) {
            auction.highestBid.totalAmount = bidAmount;
            auction.highestBid.urlString = _urlString;
            auction.highestBid.contributions = contributions;
            auction.qrMetadata.urlString = _urlString;

            // Check if auction needs to be extended (only when leading bid changes)
            unchecked {
                extend =
                    (auction.endTime - block.timestamp) < settings.timeBuffer;
                if (extend) {
                    uint256 maxAllowedEndTime = settings.scheduledEndTime +
                        settings.maxExtensionTime;
                    uint256 proposedEndTime = block.timestamp +
                        settings.timeBuffer;

                    // Only extend if we haven't reached the maximum extension limit
                    if (auction.endTime < maxAllowedEndTime) {
                        // Set end time to the smaller of proposed time or max allowed time
                        auction.endTime = proposedEndTime < maxAllowedEndTime
                            ? proposedEndTime
                            : maxAllowedEndTime;
                    } else {
                        // Already at max extension, no further extension allowed
                        extend = false;
                    }
                }
            }
        }

        emit AuctionBid(
            _tokenId,
            msg.sender,
            bidAmount,
            extend,
            auction.endTime,
            _urlString,
            _name
        );
    }

    /// @notice Contributes to a bid with a specific URL
    /// @param _tokenId The token id for auction
    /// @param _urlString The URL string of the bid to contribute to
    /// @param _name The name of the contributor
    function contributeToBid(
        uint256 _tokenId,
        string memory _urlString,
        string memory _name
    ) external nonReentrant {
        if (auction.tokenId != _tokenId) revert INVALID_TOKEN_ID();
        if (auction.settled) revert AUCTION_SETTLED();
        if (block.timestamp >= auction.endTime) revert AUCTION_OVER();

        // Find the bid with the matching URL
        uint256 bidIndex = type(uint256).max;
        for (uint256 i = 0; i < auction.bids.length; i++) {
            if (
                keccak256(bytes(auction.bids[i].urlString)) ==
                keccak256(bytes(_urlString))
            ) {
                bidIndex = i;
                break;
            }
        }

        if (bidIndex == type(uint256).max) revert BID_NOT_FOUND();

        Bid storage targetBid = auction.bids[bidIndex];

        // Check the allowance and balance
        IERC20 usdcTokenContract = IERC20(settings.usdcToken);
        uint256 contributionAmount = usdcTokenContract.allowance(
            msg.sender,
            address(this)
        );
        uint256 balance = usdcTokenContract.balanceOf(msg.sender);

        // The contribution amount is the minimum of allowance and balance
        contributionAmount = contributionAmount < balance
            ? contributionAmount
            : balance;

        // Check if the contribution meets the contribute bid reserve price
        if (contributionAmount < settings.contributeBidReservePrice)
            revert RESERVE_PRICE_NOT_MET();

        // Transfer USDC tokens to this contract
        if (
            !usdcTokenContract.transferFrom(
                msg.sender,
                address(this),
                contributionAmount
            )
        ) revert USDC_TOKEN_TRANSFER_FAILED();

        // Store the contributor's name
        auction.bidderNames[msg.sender] = _name;

        // Add contribution to the target bid
        targetBid.contributions.push(
            BidContribution({
                contributor: msg.sender,
                amount: contributionAmount,
                timestamp: block.timestamp
            })
        );
        targetBid.totalAmount += contributionAmount;

        // Update auction state if this bid becomes the highest
        bool extend = false;
        if (targetBid.totalAmount > auction.highestBid.totalAmount) {
            auction.highestBid.totalAmount = targetBid.totalAmount;
            auction.highestBid.contributions = targetBid.contributions;
            auction.qrMetadata.urlString = targetBid.urlString;

            // Check if auction needs to be extended (only when leading bid changes)
            if (
                keccak256(bytes(targetBid.urlString)) !=
                keccak256(bytes(auction.highestBid.urlString))
            ) {
                auction.highestBid.urlString = targetBid.urlString;

                unchecked {
                    extend =
                        (auction.endTime - block.timestamp) <
                        settings.timeBuffer;
                    if (extend) {
                        uint256 maxAllowedEndTime = settings.scheduledEndTime +
                            settings.maxExtensionTime;
                        uint256 proposedEndTime = block.timestamp +
                            settings.timeBuffer;

                        // Only extend if we haven't reached the maximum extension limit
                        if (auction.endTime < maxAllowedEndTime) {
                            // Set end time to the smaller of proposed time or max allowed time
                            auction.endTime = proposedEndTime <
                                maxAllowedEndTime
                                ? proposedEndTime
                                : maxAllowedEndTime;
                        } else {
                            // Already at max extension, no further extension allowed
                            extend = false;
                        }
                    }
                }
            }
        }

        emit BidContributionMade(
            _tokenId,
            _urlString,
            msg.sender,
            contributionAmount,
            targetBid.totalAmount,
            extend,
            auction.endTime,
            _name
        );
    }

    /// @notice Tries to refund USDC tokens to an address, but doesn't stop if it fails
    /// @param _to The address to refund
    /// @param _amount The amount to refund
    function _refundBidder(address _to, uint256 _amount) private {
        if (_amount == 0) return;

        IERC20 usdcTokenContract = IERC20(settings.usdcToken);
        uint256 contractBalance = usdcTokenContract.balanceOf(address(this));
        require(contractBalance >= _amount, "Insufficient contract balance");

        // Try to transfer USDC tokens back to the previous bidder
        (bool success, bytes memory data) = address(usdcTokenContract).call{
            gas: 100000
        }(abi.encodeWithSelector(IERC20.transfer.selector, _to, _amount));

        if (!success || (data.length != 0 && !abi.decode(data, (bool)))) {
            emit RefundFailed(_to, _amount, "USDC token transfer failed");
        }
    }

    /// @notice Handles critical transfers to the treasury
    /// @param _amount The amount to transfer
    function _handleTreasuryTransfer(uint256 _amount) private {
        if (_amount == 0) return;

        // Transfer USDC tokens to treasury, if it fails then revert
        IERC20 usdcTokenContract = IERC20(settings.usdcToken);
        (bool success, bytes memory data) = address(usdcTokenContract).call{
            gas: 100000
        }(
            abi.encodeWithSelector(
                IERC20.transfer.selector,
                settings.treasury,
                _amount
            )
        );
        require(
            success && (data.length == 0 || abi.decode(data, (bool))),
            "Treasury transfer failed"
        );
    }

    /// @notice Allows a whitelisted settler to manually override the current auction winner
    /// @param _bidder The address to promote to winner
    /// @param _urlString The URL string to set for this bid
    /// @param _newAmount The new amount for the bid
    /// @param _refundOriginalWinner Whether to refund the original winner
    /// @param _name The name of the new winner
    /// @dev Only whitelisted settlers can call this function
    function overrideAuctionWinner(
        address _bidder,
        string memory _urlString,
        uint256 _newAmount,
        bool _refundOriginalWinner,
        string memory _name
    ) external nonReentrant whenNotPaused {
        // Check if caller is in whitelist
        if (!_whitelist.settlers[msg.sender]) revert NOT_WHITELISTED_SETTLER();

        // Ensure the auction isn't settled yet
        if (auction.settled) revert AUCTION_SETTLED();

        // Store the original winner info
        Bid memory originalWinner = auction.highestBid;

        // Refund the original winner if requested and there was a winner
        if (
            _refundOriginalWinner &&
            auction.highestBid.contributions.length > 0 &&
            auction.highestBid.totalAmount > 0 &&
            keccak256(bytes(auction.highestBid.urlString)) !=
            keccak256(bytes("0x"))
        ) {
            // Refund all contributions from the original highest bid
            for (
                uint256 i = 0;
                i < auction.highestBid.contributions.length;
                i++
            ) {
                BidContribution storage contribution = auction
                    .highestBid
                    .contributions[i];
                _refundBidder(contribution.contributor, contribution.amount);
            }
        }

        // Update auction with new winner and name
        auction.bidderNames[_bidder] = _name;
        auction.qrMetadata.urlString = _urlString;

        // Create new winner bid and update auction state
        if (_refundOriginalWinner) {
            // Replace the entire highest bid with new data
            delete auction.highestBid.contributions;
            auction.highestBid.contributions.push(
                BidContribution({
                    contributor: _bidder,
                    amount: _newAmount,
                    timestamp: block.timestamp
                })
            );
            auction.highestBid.totalAmount = _newAmount;
            auction.highestBid.urlString = _urlString;
        } else {
            // Add new contributor to existing highest bid
            auction.highestBid.contributions.push(
                BidContribution({
                    contributor: _bidder,
                    amount: _newAmount,
                    timestamp: block.timestamp
                })
            );
            auction.highestBid.totalAmount += _newAmount;
            auction.highestBid.urlString = _urlString;
        }

        emit AuctionWinnerOverridden(
            auction.tokenId,
            originalWinner,
            auction.highestBid, // Use the updated auction.highestBid directly
            _refundOriginalWinner
        );
    }

    ///                                                          ///
    ///                    FALLBACK REFUND FUNCTIONS             ///
    ///                                                          ///

    /// @notice Checks if a bid is the winning bid
    /// @param bid The bid to check
    /// @return True if this is the winning bid
    function _isWinningBid(Bid storage bid) private view returns (bool) {
        return (keccak256(bytes(bid.urlString)) ==
            keccak256(bytes(auction.highestBid.urlString)) &&
            bid.totalAmount == auction.highestBid.totalAmount);
    }

    /// @notice Settles the current auction without processing refunds (fallback entry point)
    /// @dev Only whitelisted settlers can call this function. Use this when batch refund would exceed gas limit.
    function settleAuctionWithoutRefunds() external nonReentrant whenNotPaused {
        // Check if caller is in whitelist
        if (!_whitelist.settlers[msg.sender]) revert NOT_WHITELISTED_SETTLER();

        // Get a copy of the current auction
        Auction storage _auction = auction;

        // Ensure the auction wasn't already settled
        if (auction.settled) revert AUCTION_SETTLED();

        // Ensure the auction had started
        if (_auction.startTime == 0) revert AUCTION_NOT_STARTED();

        // Ensure the auction is over
        if (block.timestamp < _auction.endTime) revert AUCTION_ACTIVE();

        // Mark the auction as settled
        auction.settled = true;

        // Update scheduled end time to next day
        settings.scheduledEndTime += DAY_IN_SECONDS;

        // If a bid was placed:
        if (
            keccak256(bytes(_auction.highestBid.urlString)) !=
            keccak256(bytes("0x"))
        ) {
            // Cache the amount of the highest bid
            uint256 highestBid = _auction.highestBid.totalAmount;

            if (highestBid > 0) {
                // Check if enough tokens before transfer
                IERC20 usdcTokenContract = IERC20(settings.usdcToken);
                uint256 balance = usdcTokenContract.balanceOf(address(this));
                if (balance >= highestBid) {
                    _handleTreasuryTransfer(highestBid);
                }
            }

            settings.qrMetadata.validUntil = settings.scheduledEndTime;
            settings.qrMetadata.urlString = _auction.qrMetadata.urlString;
        } else {
            // resort to default QR metadata
            settings.qrMetadata.validUntil = 0;
            settings.qrMetadata.urlString = "0x";
        }

        // Reset refund tracking
        refundBidIndex = 0;
        refundContributionIndex = 0;
        allRefundsProcessed = false;

        // NOTE: We do NOT call _refundAllLosingBids() here
        // Refunds will be processed via processRefundsBatch()

        emit AuctionSettled(_auction.tokenId, _auction.highestBid);
    }

    /// @notice Process refunds in batches using existing auction.bids
    /// @param maxRefunds Maximum number of refunds to process in this batch
    /// @dev Only whitelisted settlers can call this function
    function processRefundsBatch(uint256 maxRefunds) external nonReentrant {
        // Check if caller is in whitelist
        if (!_whitelist.settlers[msg.sender]) revert NOT_WHITELISTED_SETTLER();

        // Ensure the auction is settled
        if (!auction.settled) revert AUCTION_NOT_SETTLED();

        // Ensure refunds haven't already been fully processed
        if (allRefundsProcessed) revert REFUNDS_ALREADY_PROCESSED();

        uint256 processed = 0;

        while (refundBidIndex < auction.bids.length && processed < maxRefunds) {
            Bid storage bid = auction.bids[refundBidIndex];

            // Skip winning bid
            if (_isWinningBid(bid)) {
                refundBidIndex++;
                refundContributionIndex = 0;
                continue;
            }

            // Process contributions for this bid
            while (
                refundContributionIndex < bid.contributions.length &&
                processed < maxRefunds
            ) {
                BidContribution storage c = bid.contributions[
                    refundContributionIndex
                ];
                _refundBidder(c.contributor, c.amount);
                refundContributionIndex++;
                processed++;
            }

            // Move to next bid if done with current
            if (refundContributionIndex >= bid.contributions.length) {
                refundBidIndex++;
                refundContributionIndex = 0;
            }
        }

        // Check if all refunds have been processed
        if (refundBidIndex >= auction.bids.length) {
            allRefundsProcessed = true;
            emit AllRefundsProcessed(auction.tokenId);
        }
    }

    /// @notice Create a new auction after all refunds have been processed
    /// @dev Only whitelisted settlers can call this function
    function createNewAuction() external nonReentrant whenNotPaused {
        // Check if caller is in whitelist
        if (!_whitelist.settlers[msg.sender]) revert NOT_WHITELISTED_SETTLER();

        // Ensure the auction is settled
        if (!auction.settled) revert AUCTION_NOT_SETTLED();

        // Ensure all refunds have been processed
        if (!allRefundsProcessed) revert REFUNDS_NOT_PROCESSED();

        _createAuction();
    }

    /// @notice Gets the current refund processing progress
    /// @return currentBidIndex The current bid index being processed
    /// @return currentContributionIndex The current contribution index within the bid
    /// @return totalBids Total number of bids in the auction
    /// @return isComplete Whether all refunds have been processed
    function getRefundProgress()
        external
        view
        returns (
            uint256 currentBidIndex,
            uint256 currentContributionIndex,
            uint256 totalBids,
            bool isComplete
        )
    {
        return (
            refundBidIndex,
            refundContributionIndex,
            auction.bids.length,
            allRefundsProcessed
        );
    }

    /// @notice Gets the bidder name for a specific address
    /// @param _bidder The address to get the name for
    /// @return The name of the bidder
    function getBidderName(
        address _bidder
    ) external view returns (string memory) {
        return auction.bidderNames[_bidder];
    }

    /// @notice Gets all bids for the current auction
    /// @return Array of all bids
    function getAllBids() external view returns (Bid[] memory) {
        return auction.bids;
    }

    /// @notice Gets a specific bid by URL
    /// @param _urlString The URL string of the bid to get
    /// @return The bid for the specified URL
    function getBid(
        string memory _urlString
    ) external view returns (Bid memory) {
        for (uint256 i = 0; i < auction.bids.length; i++) {
            if (
                keccak256(bytes(auction.bids[i].urlString)) ==
                keccak256(bytes(_urlString))
            ) {
                return auction.bids[i];
            }
        }
        revert BID_NOT_FOUND();
    }

    /// @notice Gets the number of bids
    /// @return Number of bids
    function getBidCount() external view returns (uint256) {
        return auction.bids.length;
    }

    ///                                                          ///
    ///                      WHITELIST MANAGEMENT               ///
    ///                                                          ///

    /// @notice Adds or removes an address from the settler whitelist
    /// @param _settler The settler address to update
    /// @param _status The new status (true = add, false = remove)
    function updateSettlerWhitelist(
        address _settler,
        bool _status
    ) external onlyOwner {
        _whitelist.settlers[_settler] = _status;
        emit SettlerWhitelistUpdated(_settler, _status);
    }

    /// @notice Checks if an address is a whitelisted settler
    /// @param _settler The address to check
    /// @return Whether the address is a whitelisted settler
    function isWhitelistedSettler(
        address _settler
    ) external view returns (bool) {
        return _whitelist.settlers[_settler];
    }

    ///                                                          ///
    ///                             PAUSE                        ///
    ///                                                          ///

    /// @notice Unpauses the auction house
    function unpause() external onlyOwner {
        _unpause();

        // If this is the first auction:
        if (!settings.launched) {
            // Mark the DAO as launched
            settings.launched = true;

            // Start the first auction
            if (!_createAuction()) {
                // In cause of failure, revert.
                revert AUCTION_CREATE_FAILED_TO_LAUNCH();
            }
        }
        // Else if the contract was paused and the previous auction was settled:
        else if (auction.settled) {
            // Start the next auction
            _createAuction();
        }
    }

    /// @notice Pauses the auction house
    function pause() external onlyOwner {
        _pause();
    }

    /// @notice Settles the latest auction when the contract is paused
    /// @dev Only whitelisted settlers can call this function
    function settleAuction() external nonReentrant whenPaused {
        // Check if caller is in whitelist
        if (!_whitelist.settlers[msg.sender]) revert NOT_WHITELISTED_SETTLER();

        _settleAuction();
    }

    ///                                                          ///
    ///                       AUCTION SETTINGS                   ///
    ///                                                          ///

    /// @notice The DAO treasury
    function treasury() external view returns (address) {
        return settings.treasury;
    }

    /// @notice The USDC token address
    function usdcToken() external view returns (address) {
        return settings.usdcToken;
    }

    /// @notice The create bid reserve price
    function createBidReservePrice() external view returns (uint256) {
        return settings.createBidReservePrice;
    }

    /// @notice The contribute bid reserve price
    function contributeBidReservePrice() external view returns (uint256) {
        return settings.contributeBidReservePrice;
    }

    /// @notice The minimum amount of time to place a bid during an active auction
    function timeBuffer() external view returns (uint256) {
        return settings.timeBuffer;
    }

    /// @notice The scheduled end time for auctions
    function scheduledEndTime() external view returns (uint256) {
        return settings.scheduledEndTime;
    }

    /// @notice The maximum extension time for auctions
    function maxExtensionTime() external view returns (uint256) {
        return settings.maxExtensionTime;
    }

    ///                                                          ///
    ///                       UPDATE SETTINGS                    ///
    ///                                                          ///

    /// @notice Updates the create bid reserve price
    /// @param _createBidReservePrice The new create bid reserve price
    function setCreateBidReservePrice(
        uint256 _createBidReservePrice
    ) external onlyOwner whenPaused {
        settings.createBidReservePrice = _createBidReservePrice;

        emit CreateBidReservePriceUpdated(_createBidReservePrice);
    }

    /// @notice Updates the contribute bid reserve price
    /// @param _contributeBidReservePrice The new contribute bid reserve price
    function setContributeBidReservePrice(
        uint256 _contributeBidReservePrice
    ) external onlyOwner whenPaused {
        settings.contributeBidReservePrice = _contributeBidReservePrice;

        emit ContributeBidReservePriceUpdated(_contributeBidReservePrice);
    }

    /// @notice Updates the time buffer of each auction
    /// @param _timeBuffer The new time buffer
    function setTimeBuffer(uint256 _timeBuffer) external onlyOwner whenPaused {
        settings.timeBuffer = _timeBuffer;

        emit TimeBufferUpdated(_timeBuffer);
    }

    /// @notice Updates the USDC token address
    /// @param _usdcToken The new USDC token address
    function setUSDCToken(address _usdcToken) external onlyOwner whenPaused {
        settings.usdcToken = _usdcToken;
    }

    /// @notice Updates the scheduled end time
    /// @param _scheduledEndTime The new scheduled end time
    function setScheduledEndTime(
        uint256 _scheduledEndTime
    ) external onlyOwner whenPaused {
        settings.scheduledEndTime = _scheduledEndTime;
    }

    /// @notice Updates the maximum extension time
    /// @param _maxExtensionTime The new maximum extension time
    function setMaxExtensionTime(
        uint256 _maxExtensionTime
    ) external onlyOwner whenPaused {
        settings.maxExtensionTime = _maxExtensionTime;

        emit MaxExtensionTimeUpdated(_maxExtensionTime);
    }

    /// @notice Sets the initial token ID
    /// @param _tokenId The token ID to start from
    /// @dev Can only be called before the first auction is launched
    function setInitialTokenId(uint256 _tokenId) external onlyOwner whenPaused {
        require(!settings.launched, "Auction already launched");
        auction.tokenId = _tokenId;
    }

    /// @notice Sets initial metadata
    /// @param _urlString The URL string
    /// @param _validUntil The validity timestamp
    /// @dev Can only be called before the first auction is launched
    function setInitialMetadata(
        string memory _urlString,
        uint256 _validUntil
    ) external onlyOwner whenPaused {
        require(!settings.launched, "Auction already launched");
        settings.qrMetadata.urlString = _urlString;
        settings.qrMetadata.validUntil = _validUntil;
    }

    /// @notice Allows the owner to withdraw any ERC20 token from the contract (escape hatch)
    /// @param token The ERC20 token address to withdraw
    /// @param to The recipient address
    /// @param amount The amount to withdraw
    function emergencyWithdrawERC20(
        address token,
        address to,
        uint256 amount
    ) external onlyOwner {
        require(to != address(0), "Invalid recipient");
        require(amount > 0, "Amount must be > 0");
        IERC20 erc20 = IERC20(token);
        uint256 contractBalance = erc20.balanceOf(address(this));
        require(contractBalance >= amount, "Insufficient contract balance");
        (bool success, bytes memory data) = address(erc20).call{gas: 100000}(
            abi.encodeWithSelector(IERC20.transfer.selector, to, amount)
        );
        require(
            success && (data.length == 0 || abi.decode(data, (bool))),
            "ERC20 withdrawal failed"
        );
        emit EmergencyWithdrawal(token, to, amount);
    }
}
