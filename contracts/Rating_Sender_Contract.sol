// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/**
 * @title RatingSender
 * @notice Sends borrower credit ratings cross-chain to Arbitrum via Hyperlane
 * @dev Deployed on Ethereum mainnet
 * 
 * Security Considerations:
 * - Access control: Only authorized raters can submit ratings
 * - Rate limiting: Prevents spam/DOS attacks on cross-chain messaging
 * - Input validation: Validates rating scores and addresses
 * - Event emission: Full audit trail for off-chain monitoring
 */

interface IMailbox {
    function dispatch(
        uint32 destinationDomain,
        bytes32 recipientAddress,
        bytes calldata messageBody
    ) external payable returns (bytes32 messageId);
    
    function quoteDispatch(
        uint32 destinationDomain,
        bytes32 recipientAddress,
        bytes calldata messageBody
    ) external view returns (uint256 fee);
}

library TypeCasts {
    function addressToBytes32(address _addr) internal pure returns (bytes32) {
        return bytes32(uint256(uint160(_addr)));
    }
}

contract RatingSender {
    // === State Variables ===
    
    // Hyperlane Mailbox contract address on Ethereum
    // Deployment: Use Ethereum mainnet Mailbox from Hyperlane docs
    IMailbox public immutable mailbox;
    
    // Arbitrum domain ID in Hyperlane (42161 for Arbitrum One)
    uint32 public constant ARBITRUM_DOMAIN = 42161;
    
    // Rating Consumer contract address on Arbitrum (as bytes32)
    bytes32 public ratingConsumer;
    
    // Access control: Authorized raters mapping
    mapping(address => bool) public authorizedRaters;
    
    // Owner for access control management
    address public owner;
    
    // Rate limiting: Last submission timestamp per borrower
    mapping(address => uint256) public lastRatingSubmission;
    uint256 public constant MIN_RATING_INTERVAL = 1 hours;
    
    // === Events ===
    
    event RatingSent(
        address indexed borrower,
        uint8 score,
        bytes32 indexed messageId,
        uint256 blockNumber,
        address indexed rater
    );
    
    event RaterAdded(address indexed rater);
    event RaterRemoved(address indexed rater);
    event ConsumerUpdated(bytes32 newConsumer);
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);
    
    // === Modifiers ===
    
    /**
     * @notice Restricts function access to contract owner
     */
    modifier onlyOwner() {
        require(msg.sender == owner, "RatingSender: caller not owner");
        _;
    }
    
    /**
     * @notice Restricts function access to authorized raters
     */
    modifier onlyAuthorizedRater() {
        require(
            authorizedRaters[msg.sender],
            "RatingSender: caller not authorized rater"
        );
        _;
    }
    
    // === Constructor ===
    
    /**
     * @param _mailbox Address of Hyperlane Mailbox on Ethereum
     * @param _ratingConsumer Address of Rating Consumer on Arbitrum (as bytes32)
     * @param _initialRaters Array of initial authorized rater addresses
     * 
     * Deployment Notes:
     * - Ethereum Mailbox: 0xc005dc82818d67AF737725bD4bf75435d065D239 (check latest)
     * - Convert Arbitrum consumer: TypeCasts.addressToBytes32()
     * - Add trusted raters (could be oracle addresses, multisig, DAO contracts)
     */
    constructor(
        address _mailbox,
        bytes32 _ratingConsumer,
        address[] memory _initialRaters
    ) {
        require(_mailbox != address(0), "Invalid mailbox");
        require(_ratingConsumer != bytes32(0), "Invalid consumer");
        
        mailbox = IMailbox(_mailbox);
        ratingConsumer = _ratingConsumer;
        owner = msg.sender;
        
        // Initialize authorized raters
        for (uint256 i = 0; i < _initialRaters.length; i++) {
            require(_initialRaters[i] != address(0), "Invalid rater");
            authorizedRaters[_initialRaters[i]] = true;
            emit RaterAdded(_initialRaters[i]);
        }
    }
    
    // === Core Functions ===
    
    /**
     * @notice Submits a credit rating for a borrower and sends it cross-chain
     * @param borrower Address of the borrower being rated
     * @param score Credit rating score (0-100)
     * @return messageId Unique identifier for the cross-chain message
     * 
     * Security Features:
     * - Access control: Only authorized raters
     * - Rate limiting: Prevents spam submissions
     * - Input validation: Score range and address checks
     * - Replay protection: Inherent in Hyperlane (messageId uniqueness)
     * 
     * Gas Considerations:
     * - Caller must provide sufficient ETH to cover Hyperlane IGP fees
     * - Use quoteDispatch() to get accurate fee estimate before calling
     */
    function submitRating(address borrower, uint8 score) 
        external 
        payable 
        onlyAuthorizedRater 
        returns (bytes32 messageId) 
    {
        // Input validation
        require(borrower != address(0), "RatingSender: invalid borrower");
        require(score <= 100, "RatingSender: score exceeds maximum");
        
        // Rate limiting check
        require(
            block.timestamp >= lastRatingSubmission[borrower] + MIN_RATING_INTERVAL,
            "RatingSender: rate limit exceeded"
        );
        
        // Update rate limiting timestamp
        lastRatingSubmission[borrower] = block.timestamp;
        
        // Encode message body: (borrower address, score, block number)
        // Block number included for staleness verification on destination
        bytes memory messageBody = abi.encode(
            borrower,
            score,
            block.number
        );
        
        // Dispatch message via Hyperlane Mailbox
        // msg.value covers Interchain Gas Payment (IGP) for relayer
        messageId = mailbox.dispatch{value: msg.value}(
            ARBITRUM_DOMAIN,
            ratingConsumer,
            messageBody
        );
        
        // Emit event for off-chain monitoring and analytics
        emit RatingSent(
            borrower,
            score,
            messageId,
            block.number,
            msg.sender
        );
        
        return messageId;
    }
    
    /**
     * @notice Quotes the fee required to send a rating message
     * @param borrower Address of the borrower
     * @param score Rating score
     * @return fee Amount of ETH required to cover cross-chain delivery
     * 
     * Usage:
     * uint256 fee = ratingSender.quoteRating(borrowerAddr, 85);
     * ratingSender.submitRating{value: fee}(borrowerAddr, 85);
     */
    function quoteRating(address borrower, uint8 score) 
        external 
        view 
        returns (uint256 fee) 
    {
        bytes memory messageBody = abi.encode(
            borrower,
            score,
            block.number
        );
        
        return mailbox.quoteDispatch(
            ARBITRUM_DOMAIN,
            ratingConsumer,
            messageBody
        );
    }
    
    /**
     * @notice Batch submit multiple ratings in a single transaction
     * @param borrowers Array of borrower addresses
     * @param scores Array of corresponding rating scores
     * @return messageIds Array of message IDs for each submission
     * 
     * Note: Gas efficient for multiple submissions, but total IGP fee
     * must be sufficient for all messages (use quoteBatchRatings)
     */
    function submitBatchRatings(
        address[] calldata borrowers,
        uint8[] calldata scores
    ) 
        external 
        payable 
        onlyAuthorizedRater 
        returns (bytes32[] memory messageIds) 
    {
        require(
            borrowers.length == scores.length,
            "RatingSender: array length mismatch"
        );
        require(borrowers.length > 0, "RatingSender: empty arrays");
        
        messageIds = new bytes32[](borrowers.length);
        uint256 totalFeeUsed = 0;
        
        for (uint256 i = 0; i < borrowers.length; i++) {
            require(borrowers[i] != address(0), "RatingSender: invalid borrower");
            require(scores[i] <= 100, "RatingSender: score exceeds maximum");
            
            // Rate limiting check
            require(
                block.timestamp >= lastRatingSubmission[borrowers[i]] + MIN_RATING_INTERVAL,
                "RatingSender: rate limit exceeded"
            );
            
            lastRatingSubmission[borrowers[i]] = block.timestamp;
            
            // Encode and send message
            bytes memory messageBody = abi.encode(
                borrowers[i],
                scores[i],
                block.number
            );
            
            // Get individual fee for this message
            uint256 messageFee = mailbox.quoteDispatch(
                ARBITRUM_DOMAIN,
                ratingConsumer,
                messageBody
            );
            
            messageIds[i] = mailbox.dispatch{value: messageFee}(
                ARBITRUM_DOMAIN,
                ratingConsumer,
                messageBody
            );
            
            totalFeeUsed += messageFee;
            
            emit RatingSent(
                borrowers[i],
                scores[i],
                messageIds[i],
                block.number,
                msg.sender
            );
        }
        
        // Refund excess payment
        if (msg.value > totalFeeUsed) {
            payable(msg.sender).transfer(msg.value - totalFeeUsed);
        }
        
        return messageIds;
    }
    
    // === Access Control Functions ===
    
    /**
     * @notice Adds a new authorized rater
     * @param rater Address to authorize
     */
    function addRater(address rater) external onlyOwner {
        require(rater != address(0), "Invalid rater");
        require(!authorizedRaters[rater], "Rater already authorized");
        
        authorizedRaters[rater] = true;
        emit RaterAdded(rater);
    }
    
    /**
     * @notice Removes an authorized rater
     * @param rater Address to deauthorize
     */
    function removeRater(address rater) external onlyOwner {
        require(authorizedRaters[rater], "Rater not authorized");
        
        authorizedRaters[rater] = false;
        emit RaterRemoved(rater);
    }
    
    /**
     * @notice Updates the Rating Consumer contract address on Arbitrum
     * @param _newConsumer New consumer address as bytes32
     */
    function updateConsumer(bytes32 _newConsumer) external onlyOwner {
        require(_newConsumer != bytes32(0), "Invalid consumer");
        
        ratingConsumer = _newConsumer;
        emit ConsumerUpdated(_newConsumer);
    }
    
    /**
     * @notice Transfers contract ownership
     * @param newOwner Address of new owner
     */
    function transferOwnership(address newOwner) external onlyOwner {
        require(newOwner != address(0), "Invalid new owner");
        
        address previousOwner = owner;
        owner = newOwner;
        emit OwnershipTransferred(previousOwner, newOwner);
    }
    
    /**
     * @notice Emergency withdraw of stuck ETH (for refunds, etc.)
     */
    function withdrawETH() external onlyOwner {
        payable(owner).transfer(address(this).balance);
    }
}
    