// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/**
 * @title RatingConsumer
 * @notice Receives cross-chain borrower ratings from Ethereum via Hyperlane
 * @dev Deployed on Arbitrum to consume rating data for LTV calculations
 * 
 * Security Considerations:
 * - Origin verification: Only accepts messages from authorized Ethereum sender
 * - Replay protection: Built into Hyperlane's messageId system
 * - Stale data handling: Rejects ratings older than MAX_RATING_AGE blocks
 * - Access control: Only Hyperlane Mailbox can call handle()
 */

interface IMailbox {
    function process(bytes calldata metadata, bytes calldata message) external;
}

contract RatingConsumer {
    // === State Variables ===
    
    // Hyperlane Mailbox contract address on Arbitrum
    // Deployment: Use actual Arbitrum Mailbox address from Hyperlane docs
    address public immutable mailbox;
    
    // Ethereum domain ID in Hyperlane (1 for Ethereum mainnet)
    uint32 public constant ETHEREUM_DOMAIN = 1;
    
    // Authorized sender address on Ethereum (Rating Sender contract)
    // Must be stored as bytes32 for Hyperlane compatibility
    bytes32 public authorizedSender;
    
    // Maximum age of rating data (in blocks) before considered stale
    // ~1 hour on Arbitrum (~4 blocks/second = 14,400 blocks)
    uint256 public constant MAX_RATING_AGE = 14400;
    
    // === Data Structures ===
    
    struct BorrowerRating {
        uint8 score;           // Rating score 0-100
        uint256 timestamp;     // Block timestamp when rating was recorded
        uint256 blockNumber;   // Block number when rating was recorded
        bool exists;           // Flag to differentiate zero rating from no rating
    }
    
    // Mapping: borrower address => rating data
    mapping(address => BorrowerRating) public borrowerRatings;
    
    // === Events ===
    
    event RatingUpdated(
        address indexed borrower,
        uint8 score,
        uint256 timestamp,
        uint256 blockNumber
    );
    
    event StaleRatingRejected(
        address indexed borrower,
        uint256 attemptedBlockNumber,
        uint256 currentBlockNumber
    );
    
    event UnauthorizedSenderRejected(
        uint32 origin,
        bytes32 sender
    );
    
    // === Modifiers ===
    
    /**
     * @notice Ensures only Hyperlane Mailbox can call the function
     * @dev Critical for preventing unauthorized message injection
     */
    modifier onlyMailbox() {
        require(
            msg.sender == mailbox,
            "RatingConsumer: caller not mailbox"
        );
        _;
    }
    
    // === Constructor ===
    
    /**
     * @param _mailbox Address of Hyperlane Mailbox on Arbitrum
     * @param _authorizedSender Address of Rating Sender on Ethereum (as bytes32)
     * 
     * Deployment Notes:
     * - Arbitrum Mailbox: Get from https://docs.hyperlane.xyz/docs/reference/contract-addresses
     * - Convert Ethereum sender address: Use TypeCasts.addressToBytes32()
     */
    constructor(address _mailbox, bytes32 _authorizedSender) {
        require(_mailbox != address(0), "Invalid mailbox");
        require(_authorizedSender != bytes32(0), "Invalid sender");
        
        mailbox = _mailbox;
        authorizedSender = _authorizedSender;
    }
    
    // === Core Functions ===
    
    /**
     * @notice Handles incoming cross-chain messages from Hyperlane
     * @param _origin Domain ID of the origin chain
     * @param _sender Address of sender on origin chain (as bytes32)
     * @param _messageBody Encoded message containing (address borrower, uint8 score, uint256 blockNumber)
     * 
     * Security Checks:
     * 1. onlyMailbox: Ensures call originates from Hyperlane Mailbox
     * 2. Origin verification: Confirms message is from Ethereum
     * 3. Sender verification: Validates sender is authorized Rating Sender contract
     * 4. Staleness check: Rejects ratings from blocks too far in the past
     */
    function handle(
        uint32 _origin,
        bytes32 _sender,
        bytes calldata _messageBody
    ) external onlyMailbox {
        // Security Check 1: Verify origin chain is Ethereum
        if (_origin != ETHEREUM_DOMAIN) {
            emit UnauthorizedSenderRejected(_origin, _sender);
            revert("RatingConsumer: invalid origin domain");
        }
        
        // Security Check 2: Verify sender is authorized
        if (_sender != authorizedSender) {
            emit UnauthorizedSenderRejected(_origin, _sender);
            revert("RatingConsumer: unauthorized sender");
        }
        
        // Decode message body
        (address borrower, uint8 score, uint256 originBlockNumber) = 
            abi.decode(_messageBody, (address, uint8, uint256));
        
        // Validate rating score range
        require(score <= 100, "RatingConsumer: invalid score");
        
        // Security Check 3: Stale data handling
        // Note: Using block.number for staleness check (timestamp could be manipulated)
        // In production, consider cross-chain block number mapping for accurate staleness
        uint256 blockAge = block.number - originBlockNumber;
        if (blockAge > MAX_RATING_AGE) {
            emit StaleRatingRejected(borrower, originBlockNumber, block.number);
            revert("RatingConsumer: stale rating data");
        }
        
        // Update borrower rating
        borrowerRatings[borrower] = BorrowerRating({
            score: score,
            timestamp: block.timestamp,
            blockNumber: block.number,
            exists: true
        });
        
        emit RatingUpdated(borrower, score, block.timestamp, block.number);
    }
    
    /**
     * @notice Calculates Loan-to-Value ratio based on borrower's credit rating
     * @param borrower Address of the borrower
     * @return ltv Loan-to-Value ratio in basis points (e.g., 7500 = 75%)
     * 
     * LTV Tiers:
     * - Rating 80-100: 75% LTV (high creditworthiness)
     * - Rating 50-79:  60% LTV (medium creditworthiness)
     * - Rating 0-49:   40% LTV (low creditworthiness)
     * - No rating:     40% LTV (conservative default)
     * 
     * Additional Staleness Check:
     * - If rating is older than MAX_RATING_AGE, treat as non-existent
     */
    function getBorrowerLTV(address borrower) external view returns (uint256 ltv) {
        BorrowerRating memory rating = borrowerRatings[borrower];
        
        // Handle case: No rating exists - return conservative LTV
        if (!rating.exists) {
            return 4000; // 40% LTV
        }
        
        // Handle case: Rating is stale - treat as non-existent
        if (block.number - rating.blockNumber > MAX_RATING_AGE) {
            return 4000; // 40% LTV (conservative default)
        }
        
        // Calculate LTV based on rating tiers
        if (rating.score >= 80) {
            return 7500; // 75% LTV
        } else if (rating.score >= 50) {
            return 6000; // 60% LTV
        } else {
            return 4000; // 40% LTV
        }
    }
    
    /**
     * @notice Retrieves full rating data for a borrower
     * @param borrower Address of the borrower
     * @return score Rating score (0-100)
     * @return timestamp When rating was recorded on Arbitrum
     * @return blockNumber Block number when recorded
     * @return exists Whether rating exists
     */
    function getBorrowerRating(address borrower) 
        external 
        view 
        returns (
            uint8 score,
            uint256 timestamp,
            uint256 blockNumber,
            bool exists
        ) 
    {
        BorrowerRating memory rating = borrowerRatings[borrower];
        return (rating.score, rating.timestamp, rating.blockNumber, rating.exists);
    }
    
    /**
     * @notice Checks if a borrower's rating is stale
     * @param borrower Address of the borrower
     * @return isStale True if rating is older than MAX_RATING_AGE blocks
     */
    function isRatingStale(address borrower) external view returns (bool) {
        BorrowerRating memory rating = borrowerRatings[borrower];
        
        if (!rating.exists) {
            return true;
        }
        
        return (block.number - rating.blockNumber) > MAX_RATING_AGE;
    }
    
    // === Admin Functions ===
    
    /**
     * @notice Updates the authorized sender address (governance function)
     * @param _newSender New authorized sender address as bytes32
     * @dev In production, add proper access control (Ownable, multisig, etc.)
     */
    function updateAuthorizedSender(bytes32 _newSender) external {
        // TODO: Add access control modifier (onlyOwner, onlyGovernance, etc.)
        require(_newSender != bytes32(0), "Invalid sender");
        authorizedSender = _newSender;
    }
}
