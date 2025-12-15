# Gasless Flashloan Arbitrage

## Overview

This project is a gasless flashloan arbitrage system built on Ethereum. It enables users to execute arbitrage trades between decentralized exchanges (Uniswap and Sushiswap) using Aave flashloans, without paying gas fees directly. The system leverages Gelato Network's relay infrastructure for meta-transactions (ERC-2771), allowing sponsored gasless execution.

The core workflow:
1. Borrow assets via Aave flashloan
2. Execute a swap on one DEX (e.g., Uniswap)
3. Execute a reverse swap on another DEX (e.g., Sushiswap)
4. Repay the flashloan plus premium
5. Keep the profit

## User Preferences

Preferred communication style: Simple, everyday language.

## Project Structure

```
contracts/
  GaslessFlashArb.sol    # Main arbitrage contract
  mocks/
    MockAavePool.sol     # Mock Aave pool for testing
    MockERC20.sol        # Mock ERC20 token
    MockRouter.sol       # Mock DEX router
scripts/
  deploy.js              # Deployment script with validation
  arbMonitor.js          # Off-chain monitoring script
test/
  GaslessFlashArb.test.js # Test suite
```

## System Architecture

### Smart Contract Layer
- **GaslessFlashArb.sol**: Main arbitrage contract implementing:
  - ERC-2771 meta-transaction support via OpenZeppelin's `ERC2771Context`
  - Reentrancy protection via `ReentrancyGuard`
  - Aave flashloan callback pattern (`executeOperation`)
  - Initiator validation for flashloan security
  - Pre-existing balance tracking for accurate profit calculation
  - Zero address validation in constructor
  - Integration with Uniswap V2 and Sushiswap routers
  - Owner-controlled profit extraction

### Development Framework
- **Hardhat 2.19.0**: Solidity development environment configured with:
  - Solidity 0.8.20 with optimizer enabled (200 runs)
  - `viaIR` compilation for gas optimization
  - ethers.js v5.7.2 for Ethereum interactions
  - Mainnet forking support via Alchemy for testing against real DEX state

### Testing Strategy
- Mock contracts simulate external dependencies:
  - `MockAavePool`: Simulates Aave's flashloan behavior with actual token transfers
  - `MockRouter`: Simulates DEX swap functionality with actual token transfers and configurable exchange rates
  - `MockERC20`: Standard ERC20 with mint function for testing
- Tests run against local Hardhat network with optional mainnet forking
- 8 passing tests covering deployment, admin functions, and withdrawals

### Scripts
- **deploy.js**: Deployment script with zero-address validation for all critical parameters
- **arbMonitor.js**: Off-chain monitoring stub using ethers.js v5 syntax for Gelato Relay integration

### Design Decisions
1. **ERC-2771 over EIP-712**: Chose OpenZeppelin's trusted forwarder pattern for simpler integration with Gelato's existing infrastructure
2. **Uniswap V2 Router Interface**: Used V2-style `swapExactTokensForTokens` for broader DEX compatibility (works with Sushiswap forks)
3. **SafeERC20**: All token transfers use SafeERC20 to handle non-standard ERC20 implementations
4. **Initiator Validation**: Added check in executeOperation to prevent unauthorized flash loan callbacks
5. **Balance Tracking**: Uses before/after balance differences instead of raw balances to handle pre-existing tokens

## External Dependencies

### Blockchain Infrastructure
- **Alchemy RPC**: Primary Ethereum node provider for mainnet forking and live network access
- **Hardhat Network**: Local development and testing with forking capabilities

### DeFi Protocols
- **Aave V3 Pool**: Provides flashloan liquidity (configured via `AAVE_POOL` env var)
- **Uniswap V2 Router**: Primary DEX for first leg of arbitrage
- **Sushiswap Router**: Secondary DEX for closing arbitrage

### Gasless Infrastructure
- **Gelato Network Relay SDK**: Handles meta-transaction submission and gas sponsorship
- **Gelato Trusted Forwarder**: On-chain address that the contract trusts for ERC-2771 calls

### Token Contracts
- **WETH**: Wrapped Ether, typically used as the flashloan asset
- **USDC**: USD Coin, typically the intermediate swap token

### Required Environment Variables
```
ALCHEMY_RPC          # Ethereum RPC endpoint
PRIVATE_KEY          # Deployer/operator wallet
GELATO_API_KEY       # For relay sponsorship
GELATO_FORWARDER     # Trusted forwarder address
AAVE_POOL            # Aave lending pool address
UNI_ROUTER           # Uniswap V2 router
SUSHI_ROUTER         # Sushiswap router
WETH                 # WETH token address
USDC                 # USDC token address
CONTRACT_ADDRESS     # Deployed GaslessFlashArb address (for monitor)
```