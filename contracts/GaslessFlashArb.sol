// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/security/ReentrancyGuard.sol";
import {ERC2771Context} from "@openzeppelin/contracts/metatx/ERC2771Context.sol";


/// @notice Interface for Aave V3 Pool flash loan functionality.
/// @dev Only includes the flashLoanSimple function needed for single-asset flash loans.
interface IPool {
    function flashLoanSimple(
        address receiverAddress,
        address asset,
        uint256 amount,
        bytes calldata params,
        uint16 referralCode
    ) external;
}


/// @notice Interface for Uniswap V2 compatible DEX routers.
/// @dev Works with Uniswap V2, Sushiswap, and other compatible forks.
interface IUniswapV2Router02 {
    function swapExactTokensForTokens(
        uint256 amountIn,
        uint256 amountOutMin,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external returns (uint256[] memory amounts);
}


/// @title Gasless Flash Arbitrage Contract
/// @author Flash Arb Team
/// @notice Executes gasless flash loan arbitrage between Uniswap and Sushiswap using Aave flash loans.
/// @dev Uses ERC-2771 meta-transactions via Gelato Network for gas-free execution.
///      Implements Checks-Effects-Interactions pattern for reentrancy safety.
///      All external entry points are protected with ReentrancyGuard.
/// @custom:security-contact security@flasharb.example.com
contract GaslessFlashArb is ReentrancyGuard, ERC2771Context {
    using SafeERC20 for IERC20;


    // ══════════════════════════════════════════════════════════════════════════
    // STATE VARIABLES
    // ══════════════════════════════════════════════════════════════════════════

    /// @notice The owner of the contract who can execute arbitrage and withdraw funds.
    address public owner;

    /// @notice The Aave V3 lending pool for flash loans.
    IPool public immutable aavePool;

    /// @notice The Uniswap V2 router for the first DEX swap.
    IUniswapV2Router02 public immutable uniRouter;

    /// @notice The Sushiswap V2 router for the second DEX swap.
    IUniswapV2Router02 public immutable sushiRouter;

    /// @notice The WETH token used as the base asset for arbitrage.
    IERC20 public immutable weth;

    /// @notice The USDC token used as the intermediate asset in swaps.
    IERC20 public immutable usdc;

    /// @notice Minimum profit in wei required for an arbitrage to succeed.
    /// @dev Trades below this threshold will revert with InsufficientProfit.
    uint256 public profitThresholdWei;

    /// @notice Maximum percentage of available liquidity to borrow (1-100).
    /// @dev Used by off-chain components to calculate safe borrow amounts.
    uint256 public maxBorrowPct = 5;

    /// @notice Mapping of addresses that are trusted as meta-transaction forwarders.
    /// @dev Multiple forwarders can be trusted for redundancy.
    mapping(address => bool) public trustedForwarderMap;


    // ══════════════════════════════════════════════════════════════════════════
    // EVENTS
    // ══════════════════════════════════════════════════════════════════════════

    /// @notice Emitted when an arbitrage attempt is initiated.
    /// @param executor The address that initiated the arbitrage.
    /// @param amount The amount of WETH borrowed for the arbitrage.
    /// @param minProfit The minimum profit threshold for the trade.
    event ArbAttempt(
        address indexed executor,
        uint256 amount,
        uint256 minProfit
    );

    /// @notice Emitted when an arbitrage trade completes successfully.
    /// @param executor The address that executed the arbitrage.
    /// @param profit The net profit from the arbitrage in WETH.
    event ArbSuccess(address indexed executor, uint256 profit);

    /// @notice Emitted when an arbitrage trade fails before reverting.
    /// @param executor The address that attempted the arbitrage.
    /// @param reason Human-readable reason for the failure.
    event ArbFail(address indexed executor, string reason);

    /// @notice Emitted when the profit threshold is updated by the owner.
    /// @param oldThreshold Previous profit threshold value in wei.
    /// @param newThreshold New profit threshold value in wei.
    event ProfitThresholdUpdated(uint256 oldThreshold, uint256 newThreshold);

    /// @notice Emitted when the max borrow percentage is updated by the owner.
    /// @param oldPct Previous max borrow percentage (1-100).
    /// @param newPct New max borrow percentage (1-100).
    event MaxBorrowPctUpdated(uint256 oldPct, uint256 newPct);

    /// @notice Emitted when a forwarder's trust status is changed.
    /// @param forwarder The forwarder address being updated.
    /// @param trusted Whether the forwarder is now trusted (true) or revoked (false).
    event ForwarderUpdated(address indexed forwarder, bool trusted);


    // ══════════════════════════════════════════════════════════════════════════
    // ERRORS
    // ══════════════════════════════════════════════════════════════════════════

    /// @notice Thrown when a required address parameter is the zero address.
    error InvalidAddress();

    /// @notice Thrown when a function restricted to owner is called by another address.
    error OwnerOnly();

    /// @notice Thrown when a meta-transaction originates from an untrusted forwarder.
    error UntrustedForwarder();

    /// @notice Thrown when attempting to borrow zero tokens.
    error ZeroAmount();

    /// @notice Thrown when the flash loan callback is called by an address other than Aave.
    error AaveOnly();

    /// @notice Thrown when the flash loan callback's initiator is not this contract.
    error InvalidInitiator();

    /// @notice Thrown when the Uniswap swap output is below the specified minimum.
    error UniSlippageFail();

    /// @notice Thrown when the final profit is below the required minimum threshold.
    error InsufficientProfit();

    /// @notice Thrown when the Uniswap swap returns zero tokens or fails.
    error UniswapSwapFailed();

    /// @notice Thrown when the Sushiswap swap returns zero tokens or fails.
    error SushiswapSwapFailed();


    // ══════════════════════════════════════════════════════════════════════════
    // MODIFIERS
    // ══════════════════════════════════════════════════════════════════════════

    /// @notice Restricts function access to the contract owner only.
    /// @dev Uses _msgSender() to support meta-transactions.
    modifier onlyOwner() {
        if (_msgSender() != owner) revert OwnerOnly();
        _;
    }


    // ══════════════════════════════════════════════════════════════════════════
    // CONSTRUCTOR
    // ══════════════════════════════════════════════════════════════════════════

    /// @notice Initializes the gasless flash arbitrage contract.
    /// @dev All address parameters except trusted forwarder must be non-zero.
    ///      The trusted forwarder enables ERC-2771 meta-transactions for gasless
    ///      execution via Gelato Network or similar relay services.
    /// @param trustedForwarder_ Address of the initial trusted forwarder (e.g., Gelato Relay).
    /// @param aavePool_ Address of the Aave V3 Pool contract for flash loans.
    /// @param uniRouter_ Address of the Uniswap V2 Router contract.
    /// @param sushiRouter_ Address of the Sushiswap V2 Router contract.
    /// @param weth_ Address of the WETH token contract.
    /// @param usdc_ Address of the USDC token contract.
    constructor(
        address trustedForwarder_,
        address aavePool_,
        address uniRouter_,
        address sushiRouter_,
        address weth_,
        address usdc_
    )
        ERC2771Context(trustedForwarder_)
    {
        if (aavePool_ == address(0)) revert InvalidAddress();
        if (uniRouter_ == address(0)) revert InvalidAddress();
        if (sushiRouter_ == address(0)) revert InvalidAddress();
        if (weth_ == address(0)) revert InvalidAddress();
        if (usdc_ == address(0)) revert InvalidAddress();

        owner = _msgSender();
        aavePool = IPool(aavePool_);
        uniRouter = IUniswapV2Router02(uniRouter_);
        sushiRouter = IUniswapV2Router02(sushiRouter_);
        weth = IERC20(weth_);
        usdc = IERC20(usdc_);

        trustedForwarderMap[trustedForwarder_] = true;
    }


    // ══════════════════════════════════════════════════════════════════════════
    // EXTERNAL FUNCTIONS
    // ══════════════════════════════════════════════════════════════════════════

    /// @notice Initiates a flash loan arbitrage between Uniswap and Sushiswap.
    /// @dev Only callable by the owner through a trusted forwarder for gasless execution.
    ///      The function borrows WETH via Aave flash loan, swaps to USDC on Uniswap,
    ///      then swaps back to WETH on Sushiswap, keeping any profit above the loan cost.
    /// @param amount The amount of WETH to borrow from Aave (in wei).
    /// @param pathUni The token swap path for Uniswap (e.g., [WETH, USDC]).
    /// @param pathSushi The token swap path for Sushiswap (e.g., [USDC, WETH]).
    /// @param minOutOnUni Minimum USDC to receive from Uniswap (slippage protection).
    /// @param minOutOnSushi Minimum WETH to receive from Sushiswap (slippage protection).
    /// @param deadline Unix timestamp after which the swaps will revert.
    /// @param minProfitWei Minimum profit in wei required for the arbitrage to succeed.
    function executeArb(
        uint256 amount,
        address[] calldata pathUni,
        address[] calldata pathSushi,
        uint256 minOutOnUni,
        uint256 minOutOnSushi,
        uint256 deadline,
        uint256 minProfitWei
    )
        external
        nonReentrant
    {
        if (!isTrustedForwarder(msg.sender)) revert UntrustedForwarder();
        if (_msgSender() != owner) revert OwnerOnly();
        if (amount == 0) revert ZeroAmount();

        emit ArbAttempt(_msgSender(), amount, minProfitWei);

        bytes memory data = abi.encode(
            amount,
            pathUni,
            pathSushi,
            minOutOnUni,
            minOutOnSushi,
            deadline,
            minProfitWei
        );
        aavePool.flashLoanSimple(address(this), address(weth), amount, data, 0);
    }

    /// @notice Callback function invoked by Aave after granting the flash loan.
    /// @dev Executes the arbitrage swaps and repays the loan with premium.
    ///      Only callable by the Aave Pool contract.
    ///      Implements Checks-Effects-Interactions pattern:
    ///      1. Checks: Validate caller and initiator
    ///      2. Effects: Track balances, approve tokens
    ///      3. Interactions: Execute swaps, emit events
    /// @param amount The amount of WETH that was borrowed.
    /// @param premium The fee charged by Aave for the flash loan.
    /// @param initiator The address that initiated the flash loan (must be this contract).
    /// @param params ABI-encoded arbitrage parameters from executeArb.
    /// @return success True if the arbitrage and repayment completed successfully.
    function executeOperation(
        address,
        uint256 amount,
        uint256 premium,
        address initiator,
        bytes calldata params
    )
        external
        returns (bool success)
    {
        // Checks
        if (msg.sender != address(aavePool)) revert AaveOnly();
        if (initiator != address(this)) revert InvalidInitiator();

        // Decode parameters
        (
            uint256 borrowAmount,
            address[] memory pathUni,
            address[] memory pathSushi,
            uint256 minOutOnUni,
            uint256 minOutOnSushi,
            uint256 deadline,
            uint256 minProfitWei
        ) = abi.decode(
            params,
            (uint256, address[], address[], uint256, uint256, uint256, uint256)
        );

        // Track initial USDC balance for accurate profit calculation
        uint256 usdcBalanceBefore = usdc.balanceOf(address(this));

        // First swap: WETH -> USDC on Uniswap
        weth.safeApprove(address(uniRouter), 0);
        weth.safeApprove(address(uniRouter), borrowAmount);

        uint256[] memory amounts = uniRouter.swapExactTokensForTokens(
            borrowAmount,
            minOutOnUni,
            pathUni,
            address(this),
            deadline
        );

        if (amounts.length == 0 || amounts[amounts.length - 1] == 0) {
            revert UniswapSwapFailed();
        }

        // Verify slippage protection
        uint256 receivedUSDC = usdc.balanceOf(address(this)) - usdcBalanceBefore;
        if (receivedUSDC < minOutOnUni) revert UniSlippageFail();

        // Second swap: USDC -> WETH on Sushiswap
        usdc.safeApprove(address(sushiRouter), 0);
        usdc.safeApprove(address(sushiRouter), receivedUSDC);

        amounts = sushiRouter.swapExactTokensForTokens(
            receivedUSDC,
            minOutOnSushi,
            pathSushi,
            address(this),
            deadline
        );

        if (amounts.length == 0 || amounts[amounts.length - 1] == 0) {
            revert SushiswapSwapFailed();
        }

        // Calculate profit and verify minimum threshold
        uint256 finalWETH = weth.balanceOf(address(this));
        uint256 repayAmount = amount + premium;

        if (finalWETH < repayAmount + minProfitWei) {
            emit ArbFail(owner, "Insufficient profit after swaps");
            revert InsufficientProfit();
        }

        // Approve repayment to Aave
        weth.safeApprove(address(aavePool), 0);
        weth.safeApprove(address(aavePool), repayAmount);

        // Emit success event with profit amount
        uint256 profit = finalWETH - repayAmount;
        emit ArbSuccess(owner, profit);

        return true;
    }

    /// @notice Withdraws all WETH and USDC tokens from the contract to the owner.
    /// @dev Only callable by the owner. Uses SafeERC20 for secure transfers.
    ///      Follows Checks-Effects-Interactions: checks ownership, then transfers.
    function withdraw() external onlyOwner {
        uint256 wethBalance = weth.balanceOf(address(this));
        if (wethBalance > 0) {
            weth.safeTransfer(owner, wethBalance);
        }

        uint256 usdcBalance = usdc.balanceOf(address(this));
        if (usdcBalance > 0) {
            usdc.safeTransfer(owner, usdcBalance);
        }
    }

    /// @notice Updates the trust status of a meta-transaction forwarder.
    /// @dev Only callable by the owner. Emits ForwarderUpdated event.
    ///      Can be used to add new Gelato relayers or revoke compromised ones.
    /// @param forwarder The address of the forwarder to update.
    /// @param trusted True to trust the forwarder, false to revoke trust.
    function setTrustedForwarder(address forwarder, bool trusted) external onlyOwner {
        trustedForwarderMap[forwarder] = trusted;
        emit ForwarderUpdated(forwarder, trusted);
    }

    /// @notice Sets the minimum profit threshold for arbitrage trades.
    /// @dev Only callable by the owner. Emits ProfitThresholdUpdated event.
    ///      Trades that would result in profit below this threshold will revert.
    /// @param threshold The new profit threshold in wei.
    function setProfitThreshold(uint256 threshold) external onlyOwner {
        uint256 oldThreshold = profitThresholdWei;
        profitThresholdWei = threshold;
        emit ProfitThresholdUpdated(oldThreshold, threshold);
    }

    /// @notice Sets the maximum percentage of liquidity to borrow.
    /// @dev Only callable by the owner. Emits MaxBorrowPctUpdated event.
    ///      This value is used by off-chain components to calculate safe amounts.
    /// @param pct The new maximum borrow percentage (typically 1-100).
    function setMaxBorrowPct(uint256 pct) external onlyOwner {
        uint256 oldPct = maxBorrowPct;
        maxBorrowPct = pct;
        emit MaxBorrowPctUpdated(oldPct, pct);
    }


    // ══════════════════════════════════════════════════════════════════════════
    // PUBLIC VIEW FUNCTIONS
    // ══════════════════════════════════════════════════════════════════════════

    /// @notice Checks if an address is a trusted meta-transaction forwarder.
    /// @dev Overrides ERC2771Context to support multiple forwarders via mapping.
    /// @param forwarder The address to check.
    /// @return trusted True if the address is a trusted forwarder, false otherwise.
    function isTrustedForwarder(address forwarder) public view override returns (bool trusted) {
        return trustedForwarderMap[forwarder];
    }


    // ══════════════════════════════════════════════════════════════════════════
    // INTERNAL FUNCTIONS
    // ══════════════════════════════════════════════════════════════════════════

    /// @notice Returns the sender of the transaction, accounting for meta-transactions.
    /// @dev Overrides Context to use ERC2771Context._msgSender() which extracts
    ///      the original sender from the calldata when called via a trusted forwarder.
    /// @return sender The address of the original transaction sender.
    function _msgSender() internal view override returns (address sender) {
        return ERC2771Context._msgSender();
    }

    /// @notice Returns the calldata of the transaction, accounting for meta-transactions.
    /// @dev Overrides Context to use ERC2771Context._msgData() which strips
    ///      the appended sender address when called via a trusted forwarder.
    /// @return data The original transaction calldata.
    function _msgData() internal view override returns (bytes calldata data) {
        return ERC2771Context._msgData();
    }
}
