Cross-Chain Credit Rating System
A Hyperlane-powered cross-chain messaging system that enables credit rating transmission from Ethereum to Arbitrum for decentralized lending protocols.

Overview
This project implements a secure cross-chain credit rating infrastructure consisting of two smart contracts:

RatingSender (Ethereum): Allows authorized raters to submit borrower credit scores

RatingConsumer (Arbitrum): Receives ratings and calculates Loan-to-Value (LTV) ratios for lending protocols

The system leverages Hyperlane for secure, permissionless cross-chain messaging.​

Architecture
text
┌─────────────────────────────────┐         ┌─────────────────────────────────┐
│       Ethereum Mainnet          │         │       Arbitrum One              │
│                                 │         │                                 │
│  ┌──────────────────────────┐  │         │  ┌──────────────────────────┐  │
│  │   RatingSender.sol       │  │         │  │   RatingConsumer.sol     │  │
│  │                          │  │         │  │                          │  │
│  │  • Access Control        │  │ Hyperlane  │  • Origin Verification   │  │
│  │  • Rate Limiting         │──┼────────>│  │  • Stale Data Rejection  │  │
│  │  • Batch Operations      │  │ Mailbox │  │  • LTV Calculation       │  │
│  └──────────────────────────┘  │         │  └──────────────────────────┘  │
└─────────────────────────────────┘         └─────────────────────────────────┘
Features
Security Features
✅ Origin Verification: Only accepts messages from authorized chains

✅ Sender Authentication: Whitelist-based sender validation

✅ Staleness Protection: Rejects ratings older than 1 hour

✅ Rate Limiting: Prevents spam with minimum 1-hour intervals

✅ Replay Protection: Built into Hyperlane's messageId system

✅ Access Control: Role-based permissions for raters

Functional Features
📊 Dynamic LTV Calculation: Automatic loan-to-value ratios based on credit scores

📦 Batch Operations: Submit multiple ratings in a single transaction

💰 Gas Optimization: Efficient cross-chain messaging with fee quoting

📡 Event Emission: Complete audit trail for off-chain monitoring

🔄 Governance Functions: Owner-controlled configuration updates

LTV Calculation Logic
Credit Score Range	LTV Ratio	Risk Level
80 - 100	75%	Low Risk
50 - 79	60%	Medium Risk
0 - 49	40%	High Risk
No Rating	40%	Conservative Default
Smart Contracts
RatingSender.sol (Ethereum)
Key Functions:

submitRating(address borrower, uint8 score): Submit a single rating

submitBatchRatings(address[] borrowers, uint8[] scores): Batch submission

quoteRating(address borrower, uint8 score): Get cross-chain fee estimate

addRater(address rater): Add authorized rater (owner only)

removeRater(address rater): Remove rater (owner only)

Events:

RatingSent(address indexed borrower, uint8 score, bytes32 indexed messageId, uint256 blockNumber, address indexed rater)

RaterAdded(address indexed rater)

RaterRemoved(address indexed rater)

RatingConsumer.sol (Arbitrum)
Key Functions:

handle(uint32 origin, bytes32 sender, bytes messageBody): Hyperlane message handler

getBorrowerLTV(address borrower): Returns LTV in basis points

getBorrowerRating(address borrower): Returns full rating data

isRatingStale(address borrower): Check rating freshness

Events:

RatingUpdated(address indexed borrower, uint8 score, uint256 timestamp, uint256 blockNumber)

StaleRatingRejected(address indexed borrower, uint256 attemptedBlockNumber, uint256 currentBlockNumber)

UnauthorizedSenderRejected(uint32 origin, bytes32 sender)

Installation & Setup
Prerequisites
Node.js v16+ and npm

MetaMask or compatible Web3 wallet

ETH on Ethereum and Arbitrum (or testnet equivalents)

Hardhat or Foundry (optional for advanced deployment)

Quick Start with Remix IDE
Open Remix: Visit https://remix.ethereum.org

Create Contract Files:

Create RatingSender.sol and paste the contract code

Create RatingConsumer.sol and paste the contract code

Compile:

Select Solidity compiler version 0.8.19

Click "Compile"

Deploy RatingSender (Ethereum):

Connect MetaMask to Ethereum Mainnet

Select "Injected Provider - MetaMask"

Deploy with parameters:

text
_mailbox: 0xc005dc82818d67AF737725bD4bf75435d065D239
_ratingConsumer: 0x0000000000000000000000000000000000000000000000000000000000000000
Save deployed address

Deploy RatingConsumer (Arbitrum):

Switch MetaMask to Arbitrum One

Deploy with parameters:

text
_mailbox: 0x979Ca5202784112f4738403dBec5D0F3B9daabB9
_authorizedSender: <RatingSender address as bytes32>
Save deployed address

Update Consumer Address:

Switch back to Ethereum

Call updateConsumer() on RatingSender with RatingConsumer address (as bytes32)

Advanced Setup with Hardhat
bash
# Install dependencies
npm install --save-dev hardhat @nomicfoundation/hardhat-toolbox dotenv

# Configure networks in hardhat.config.js
# Create deployment scripts in scripts/

# Deploy
npx hardhat run scripts/deploy-sender.js --network ethereum
npx hardhat run scripts/deploy-consumer.js --network arbitrum
npx hardhat run scripts/update-sender.js --network ethereum
See full Hardhat setup in the deployment guide above.

Usage Example
Submit a Rating
javascript
// 1. Get fee quote
const fee = await ratingSender.quoteRating(borrowerAddress, 85);

// 2. Submit rating
const tx = await ratingSender.submitRating(
  borrowerAddress, 
  85,
  { value: fee }
);

// 3. Wait for Hyperlane relayer (2-5 minutes)
await tx.wait();
Query LTV on Arbitrum
javascript
// After message is delivered
const ltv = await ratingConsumer.getBorrowerLTV(borrowerAddress);
// Returns: 7500 (75% LTV for score 85)
Batch Submission
javascript
const borrowers = [addr1, addr2, addr3];
const scores = [85, 60, 45];

const totalFee = await ratingSender.quoteBatchRatings(borrowers, scores);
const tx = await ratingSender.submitBatchRatings(
  borrowers,
  scores,
  { value: totalFee }
);
Contract Addresses
Mainnet
Contract	Network	Address
RatingSender	Ethereum	TBD (deploy your own)
RatingConsumer	Arbitrum	TBD (deploy your own)
Hyperlane Mailbox	Ethereum	0xc005dc82818d67AF737725bD4bf75435d065D239
Hyperlane Mailbox	Arbitrum	0x979Ca5202784112f4738403dBec5D0F3B9daabB9
Testnet (Recommended for Testing)
Contract	Network	Address
Hyperlane Mailbox	Sepolia	Check Hyperlane Docs
Hyperlane Mailbox	Arbitrum Sepolia	Check Hyperlane Docs
Testing
Manual Testing Flow
Deploy contracts on testnets (Sepolia + Arbitrum Sepolia)

Add your address as authorized rater

Get testnet ETH from faucets

Submit test rating with sufficient IGP fee

Wait 2-5 minutes for cross-chain delivery

Verify rating and LTV on Arbitrum

Unit Testing (Hardhat)
bash
npx hardhat test
Integration Testing
See test/integration/ for full cross-chain testing scenarios.

Security Considerations
Auditing Status
⚠️ This code has NOT been audited. Use at your own risk. Recommended actions before production:

Professional security audit

Formal verification of critical functions

Extensive testnet testing

Bug bounty program

Multi-sig ownership

Known Limitations
Block number staleness: Cross-chain block numbers may not align perfectly

IGP fee volatility: Cross-chain fees can fluctuate

Relayer dependency: Relies on Hyperlane relayers for message delivery

Centralized raters: Trust assumptions on authorized rater addresses

Best Practices
Always test on testnets first

Use multi-sig wallets for owner/rater roles

Monitor events for suspicious activity

Implement gradual rollout with rate limits

Have emergency pause mechanisms (upgrade contract to add)

Gas Costs (Estimates)
Operation	Network	Estimated Gas	Approx. Cost (ETH)
Deploy RatingSender	Ethereum	~2,500,000	0.025 - 0.15 ETH
Deploy RatingConsumer	Arbitrum	~2,000,000	0.001 - 0.005 ETH
Submit Rating	Ethereum	~150,000 + IGP	0.003 - 0.015 ETH
Receive Rating	Arbitrum	~80,000 (paid by relayer)	-
Gas costs vary based on network congestion. IGP (Interchain Gas Payment) fees are separate.

Development Roadmap
 Core cross-chain rating system

 Access control and security features

 Batch operations

 Multi-chain support (add more L2s)

 Decentralized rater governance

 Oracle integration for automated ratings

 Emergency pause mechanism

 Upgradeable contract pattern

 Advanced staleness detection with oracles

Contributing
Contributions welcome! Please:

Fork the repository

Create a feature branch

Write tests for new functionality

Submit a pull request with detailed description

License
MIT License - see LICENSE file for details.

Resources
Hyperlane Documentation

Solidity Documentation

Hardhat Documentation

Remix IDE

Support & Community
Issues: GitHub Issues

Discussions: GitHub Discussions

Twitter: @YourProject

Acknowledgments
Hyperlane for cross-chain messaging infrastructure

OpenZeppelin for security patterns inspiration

Ethereum and Arbitrum communities
