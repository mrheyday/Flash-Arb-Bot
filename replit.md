# Gasless Flashloan Arbitrage

## Overview
This project implements a gasless flashloan arbitrage system on Ethereum, leveraging Aave flashloans and Gelato Network's meta-transaction infrastructure. It enables users to perform arbitrage trades between decentralized exchanges like Uniswap and Sushiswap without directly paying gas fees. The system's core function involves borrowing assets via a flashloan, executing a swap on one DEX, a reverse swap on another, repaying the flashloan, and retaining the profit. The project aims to provide a robust and efficient solution for decentralized finance (DeFi) arbitrage.

## User Preferences
Preferred communication style: Simple, everyday language.

## System Architecture

### Smart Contract Layer
The core logic resides in `GaslessFlashArb.sol`, which supports ERC-2771 meta-transactions via OpenZeppelin's `ERC2771Context`, incorporates `ReentrancyGuard` for security, and implements the Aave flashloan callback pattern (`executeOperation`). It includes initiator validation, pre-existing balance tracking for accurate profit calculation, zero-address validation, and owner-controlled profit extraction. Integration with Uniswap V2 and Sushiswap routers facilitates arbitrage execution.

### Solidity Best Practices Applied
The contract follows 100% of official Solidity documentation guidelines:

**Order of Layout (Per Style Guide):**
1. Pragma statements
2. Import statements
3. Interfaces (IPool, IUniswapV2Router02) - at file level before contract
4. Contract declaration

**Inside Contract Order (Per Style Guide Section 1046-1071):**
1. Type declarations (using SafeERC20)
2. State variables (owner, aavePool, routers, tokens, settings, mappings)
3. Events (ArbAttempt, ArbSuccess, ArbFail, ProfitThresholdUpdated, MaxBorrowPctUpdated, ForwarderUpdated)
4. Errors (InvalidAddress, OwnerOnly, UntrustedForwarder, ZeroAmount, AaveOnly, InvalidInitiator, UniSlippageFail, InsufficientProfit, UniswapSwapFailed, SushiswapSwapFailed)
5. Modifiers (onlyOwner)
6. Functions (constructor → external → public view → internal)

**NatSpec Documentation (Per natspec-format.rst):**
- `@title`, `@author`, `@notice`, `@dev` for contract-level docs
- `@param` and `@return` for all function parameters
- `@custom:security-contact` for security reporting
- All custom errors documented with `@notice`
- All events documented with `@notice` and `@param`
- Interfaces documented with `@notice` and `@dev`

**Style Guide Compliance (Per style-guide.rst):**
- Function ordering: constructor → external → public → internal → private
- Within each visibility group: state-changing functions before view/pure
- Modifier order: visibility → mutability → virtual → override → custom
- 4-space indentation throughout
- Two blank lines between top-level declarations
- Single blank line between functions within a group
- Maximum 120 character line length with proper wrapping
- Section divider comments for organization

**Naming Conventions (Per style-guide.rst lines 1098-1303):**
- Contract/Interface names: CapWords (GaslessFlashArb, IPool, IUniswapV2Router02)
- Event names: CapWords (ArbAttempt, ArbSuccess, ForwarderUpdated)
- Error names: CapWords (InvalidAddress, OwnerOnly, ZeroAmount)
- Function names: mixedCase (executeArb, executeOperation, withdraw)
- Function arguments: mixedCase (trustedForwarder_, aavePool_, minProfitWei)
- State variables: mixedCase (owner, profitThresholdWei, maxBorrowPct)
- Constants would use: UPPER_CASE_WITH_UNDERSCORES
- Modifier names: mixedCase (onlyOwner)
- Trailing underscore for constructor params to avoid shadowing (trustedForwarder_)

**Security Patterns (Per security-considerations.rst):**
- Checks-Effects-Interactions pattern in executeOperation and all state-changing functions
- ReentrancyGuard (nonReentrant) on external entry point (executeArb)
- Custom errors for gas-efficient reverts (10 custom errors defined)
- SafeERC20 for all token operations (safeApprove, safeTransfer)
- Zero-address validation in constructor for all critical addresses
- Initiator validation in flash loan callback
- Caller validation (AaveOnly, OwnerOnly, UntrustedForwarder)

**Events (Per contracts/events.rst):**
- Up to 3 indexed parameters for efficient filtering
- All admin actions emit events for transparency
- Arbitrage lifecycle events for monitoring

### Development Framework
The project uses Hardhat 2.19.0 for development, configured with Solidity 0.8.20 (optimizer enabled, 200 runs, `viaIR` compilation), and ethers.js v5.7.2. It supports mainnet forking via Alchemy for realistic testing.

### Testing Strategy
Testing utilizes mock contracts (`MockAavePool`, `MockRouter`, `MockERC20`) to simulate external dependencies. Tests run on a local Hardhat network with optional mainnet forking, ensuring comprehensive coverage of deployment, admin functions, and withdrawals.

### Design Decisions
- **ERC-2771:** Chosen for simpler integration with Gelato's existing infrastructure over EIP-712.
- **Uniswap V2 Router Interface:** Used for broad DEX compatibility.
- **SafeERC20:** Employed for all token transfers to handle non-standard ERC20 implementations.
- **Initiator Validation:** Prevents unauthorized flashloan callbacks.
- **Balance Tracking:** Uses balance differences for accurate profit calculation.

### Foundry Development Guidelines
The project supports Foundry with a standard project structure (`src/`, `test/`, `script/`, `lib/`). It adheres to specific naming conventions (PascalCase for contracts, mixedCase for functions, SCREAMING_SNAKE_CASE for constants), and rigorous testing requirements including unit, fuzz, and invariant testing with descriptive naming (`test_FunctionName_Condition`, `testFuzz_FunctionName`, `invariant_PropertyName`). Security practices like reentrancy protection, access control, and CEI pattern are emphasized.

### Echidna Fuzzing Guidelines
Echidna is integrated for property-based fuzzing, with invariants defined as `echidna_*` functions. It supports property, assertion, and optimization modes, configurable via `echidna.yaml` for parameters like `testLimit`, `seqLen`, and `maxValue`. Best practices include starting simple, using bounded values, tracking state with ghost variables, and combining with Foundry.

### CI/CD Checks Script
A `run-checks.sh` script automates quality assurance, covering:
- **Linting & Formatting:** Prettier, Solhint, ESLint, Flake8.
- **Testing & Coverage:** `forge test`, `forge coverage`.
- **Security Analysis:** Slither, Aderyn, Mythril (optional), Echidna (optional).
- **Other:** ShellCheck.

## External Dependencies

### Blockchain Infrastructure
- **Alchemy RPC:** Ethereum node provider.
- **Hardhat Network:** Local development and testing.

### DeFi Protocols
- **Aave V3 Pool:** Flashloan liquidity.
- **Uniswap V2 Router:** Primary DEX for arbitrage.
- **Sushiswap Router:** Secondary DEX for arbitrage.

### Gasless Infrastructure
- **Gelato Network Relay SDK:** Meta-transaction submission and gas sponsorship.
- **Gelato Trusted Forwarder:** On-chain address for ERC-2771 calls.

### Token Contracts
- **WETH:** Wrapped Ether.
- **USDC:** USD Coin.

### Environment Variables
- `ALCHEMY_RPC`
- `PRIVATE_KEY`
- `GELATO_API_KEY`
- `GELATO_FORWARDER`
- `AAVE_POOL`
- `UNI_ROUTER`
- `SUSHI_ROUTER`
- `WETH`
- `USDC`
- `CONTRACT_ADDRESS`