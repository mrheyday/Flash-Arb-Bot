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

## Foundry Development Guidelines

This project supports both Hardhat and Foundry tooling. When using Foundry, follow these standards:

### Foundry Standards
- Project structure: `src/` for contracts, `test/` for tests, `script/` for deployment scripts, `lib/` for dependencies
- Use forge-std for testing framework
- Use named imports: `import {Contract} from "src/Contract.sol"`
- Follow NatSpec documentation for all public/external functions
- Enable dynamic test linking for large projects: `dynamic_test_linking = true`
- DO NOT modify `foundry.toml` without explaining the change first

### Naming Conventions
**Contract Files:**
- PascalCase for contracts: `MyContract.sol`
- Interface prefix: `IMyContract.sol`
- Test suffix: `MyContract.t.sol`
- Script suffix: `Deploy.s.sol`

**Functions and Variables:**
- mixedCase for functions: `deposit()`, `getUserBalance()`
- SCREAMING_SNAKE_CASE for constants/immutables: `MAX_SUPPLY`, `OWNER`
- PascalCase for structs/enums: `UserInfo`, `Status`

**Test Naming:**
- `test_FunctionName_Condition` for unit tests
- `test_RevertWhen_Condition` for revert tests
- `testFuzz_FunctionName` for fuzz tests
- `invariant_PropertyName` for invariant tests
- `testFork_Scenario` for fork tests

### Testing Requirements
**Unit Testing:**
- Test both positive and negative cases
- Use `vm.expectRevert()` for testing expected failures
- Use descriptive assertion messages
- Never place assertions in `setUp()` functions

**Fuzz Testing:**
- Use appropriate parameter types to avoid overflows (uint96 vs uint256)
- Use `vm.assume()` to exclude invalid inputs
- Use fixtures for specific edge cases
- Configure sufficient runs: `fuzz = { runs = 1000 }`

**Invariant Testing:**
- Use `invariant_` prefix
- Implement handler-based testing for complex protocols
- Use ghost variables to track state
- Use bounded inputs with `bound()` function

### Security Practices
- Implement reentrancy protection (ReentrancyGuard)
- Use access control patterns (Ownable, AccessControl)
- Follow CEI (Checks-Effects-Interactions) pattern
- Run `forge lint` to catch security and style issues
- Address high-severity lints: incorrect-shift, divide-before-multiply

### Forge Commands
```bash
# Build & Test
forge build
forge test
forge test -vvv                    # Detailed trace
forge test --match-test <pattern>  # Specific tests
forge coverage                     # Coverage report

# Dependencies
forge install <dependency>
forge update
forge remappings

# Deployment
forge script script/Deploy.s.sol --broadcast --verify
forge script script/Deploy.s.sol --resume  # Resume failed

# Analysis
forge lint
forge lint --severity high
forge doc
```

### Cast Commands
```bash
cast call <address> <sig> [args]   # Read-only call
cast send <address> <sig> [args]   # Transaction
cast balance <address>             # ETH balance
cast sig <signature>               # Function selector
cast abi-encode <sig> [args]       # ABI encode
```

### Anvil Local Development
```bash
anvil                              # Start local node
anvil --fork-url <rpc_url>         # Fork mainnet
anvil --fork-block-number <number> # Fork at block
```

### foundry.toml Configuration Pattern
```toml
[profile.default]
src = "src"
out = "out"
libs = ["lib"]
dynamic_test_linking = true
solc_version = "0.8.20"
optimizer = true
optimizer_runs = 200

[fuzz]
runs = 1000

[invariant]
runs = 256
depth = 15
fail_on_revert = false

[rpc_endpoints]
mainnet = "${MAINNET_RPC_URL}"

[etherscan]
mainnet = { key = "${ETHERSCAN_API_KEY}" }
```

### Project Structure (Foundry)
```
project/
├── foundry.toml
├── src/
│   ├── interfaces/
│   ├── libraries/
│   └── MyContract.sol
├── test/
│   ├── unit/
│   ├── fuzz/
│   ├── invariant/
│   │   └── handlers/
│   └── fork/
├── script/
│   └── Deploy.s.sol
└── lib/
```

### Example Foundry Task Request

When requesting a new contract implementation, include:
1. Contract requirements and features
2. Testing scope (unit, fuzz, invariant)
3. Deployment requirements
4. Security considerations

**Example prompt:**
```
I need to create a vault contract with the following features:
- ERC4626 compliant vault
- Deposit/withdraw functionality with fees
- Reward distribution mechanism
- Access controls for admin functions
- Include comprehensive testing (unit, fuzz, invariant)
- Include deployment script with verification
- Follow all security best practices

Please provide the complete implementation with proper Foundry project structure,
including invariant tests with handlers to verify vault properties.
```

**Expected deliverables:**
- `src/Vault.sol` - Main vault contract with ERC4626, fees, rewards, access control
- `src/interfaces/IVault.sol` - Interface definition
- `test/unit/Vault.t.sol` - Unit tests for all functionality
- `test/fuzz/VaultFuzz.t.sol` - Fuzz tests for deposit/withdraw
- `test/invariant/VaultInvariant.t.sol` - Invariant tests
- `test/invariant/handlers/VaultHandler.sol` - Handler with ghost variables
- `script/Deploy.s.sol` - Deployment script with verification

**Key invariants to test:**
- `totalSupply == sum of all user balances`
- `totalAssets >= totalSupply` (accounting for fees)
- `ghost_depositSum >= ghost_withdrawSum`
- Share price only increases (excluding fee deductions)

## Echidna Fuzzing Guidelines

Echidna is a property-based fuzzer for Ethereum smart contracts. It generates random transaction sequences to falsify user-defined invariants.

### Writing Echidna Invariants
Invariants are Solidity functions that:
- Begin with `echidna_` prefix
- Have no arguments
- Return a boolean

```solidity
// Example: balance should never go below 20
function echidna_check_balance() public returns (bool) {
    return balance >= 20;
}

// Example: test that a bug flag can be triggered
function echidna_test() public returns (bool) {
    return !bugTriggered;
}
```

### Echidna Test Modes
- **Property mode** (default): Test `echidna_*` functions return true
- **Assertion mode**: Test that `assert()` statements never fail
- **Optimization mode**: Find inputs that maximize/minimize a value

### Configuration (echidna.yaml)
```yaml
# Basic configuration
testLimit: 50000          # Number of test sequences
seqLen: 100               # Maximum sequence length
shrinkLimit: 5000         # Shrinking attempts for counterexamples

# Test mode
testMode: property        # property | assertion | optimization
checkAsserts: true        # Also check assert() statements

# Corpus and coverage
corpusDir: "corpus"       # Save corpus for replay/analysis
coverage: true            # Enable coverage-guided fuzzing

# Time and block manipulation
maxTimeDelay: 604800      # Max time delay between txs (1 week)
maxBlockDelay: 60480      # Max block delay between txs

# Value generation
maxValue: 100000000000000000000  # Max ETH value in txs

# Contract configuration
allContracts: true        # Test all contracts in scope
filterFunctions: []       # Filter specific functions
```

### Echidna Commands
```bash
# Run echidna on a contract
echidna contract.sol

# Run with config file
echidna contract.sol --config echidna.yaml

# Run with Foundry project
echidna . --contract MyContract

# Run in assertion mode
echidna contract.sol --test-mode assertion

# Generate coverage report
echidna contract.sol --corpus-dir corpus
```

### Coverage Markers
After fuzzing, Echidna generates coverage reports with line markers:
- `*` - Execution ended with STOP (success)
- `r` - Execution ended with REVERT
- `o` - Execution ended with out-of-gas
- `e` - Execution ended with other error (assertion failure, etc.)

### Echidna Test Examples

**Basic Property Test:**
```solidity
contract PropertyTest {
    uint256 public balance;
    
    function deposit(uint256 amount) public {
        balance += amount;
    }
    
    function withdraw(uint256 amount) public {
        require(amount <= balance);
        balance -= amount;
    }
    
    // Invariant: balance can never underflow
    function echidna_no_underflow() public returns (bool) {
        return balance >= 0;  // Always true in Solidity 0.8+
    }
}
```

**Assertion Mode Test:**
```solidity
contract AssertionTest {
    mapping(address => uint256) public balances;
    uint256 public totalSupply;
    
    function mint(address to, uint256 amount) public {
        balances[to] += amount;
        totalSupply += amount;
    }
    
    function burn(address from, uint256 amount) public {
        require(balances[from] >= amount);
        balances[from] -= amount;
        totalSupply -= amount;
        
        // This assert should never fail
        assert(totalSupply >= balances[from]);
    }
}
```

**Multi-Contract Test:**
```solidity
contract Target {
    bool public bug = true;
    
    function trigger() public {
        bug = false;
    }
}

contract EchidnaTest {
    Target target;
    
    constructor() {
        target = new Target();
    }
    
    function echidna_bug_not_triggered() public returns (bool) {
        return target.bug();
    }
}
```

### Integration with Foundry
Echidna can be used alongside Foundry. Place echidna tests in:
- `test/echidna/` or `echidna/` directory
- Use `echidna.yaml` for configuration

```
project/
├── foundry.toml
├── echidna.yaml
├── src/
├── test/
│   ├── unit/
│   └── echidna/
│       └── EchidnaVault.sol
└── echidna/
    └── VaultEchidna.sol
```

### Best Practices
1. **Start simple**: Test one property at a time
2. **Use bounded values**: Avoid overflow issues with smaller types
3. **Track state**: Use ghost variables for complex invariants
4. **Combine with Foundry**: Use Foundry for unit/fuzz tests, Echidna for invariants
5. **Corpus persistence**: Save corpus to continue fuzzing across runs
6. **Coverage analysis**: Review coverage to ensure all paths are tested

## CI/CD Checks Script

The project includes `run-checks.sh` for comprehensive quality checks:

```bash
./run-checks.sh
```

### Check Categories

**Linting & Formatting:**
- Prettier (Solidity formatting)
- Solhint (Solidity linting)
- ESLint (JS/TS linting)
- Flake8 (Python linting)

**Testing & Coverage:**
- `forge test` - Foundry tests
- `forge coverage` - Coverage report

**Security Analysis:**
- Slither - Static analysis
- Aderyn - Security scanner
- Mythril (optional) - Symbolic execution
- Echidna (optional) - Property-based fuzzing

**Other:**
- ShellCheck - Shell script linting

### Tool Installation Notes
Some tools require local installation:
- Slither: `pip install slither-analyzer`
- Aderyn: `cargo install aderyn`
- Mythril: `pip install mythril`
- Echidna: Download from releases or build with Nix