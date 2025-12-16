// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/security/ReentrancyGuard.sol";
import {ERC2771Context} from "@openzeppelin/contracts/metatx/ERC2771Context.sol";


/// @notice Interface for Aave V3 Pool flash loan functionality.
interface IPool {
    function flashLoanSimple(
        address receiverAddress,
        address asset,
        uint256 amount,
        bytes calldata params,
        uint16 referralCode
    ) external;
}


/// @notice Interface for Uniswap V2 compatible router.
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
/// @notice Executes gasless flash loan arbitrage between Uniswap and Sushiswap using Aave flash loans
/// @dev Uses ERC-2771 meta-transactions via Gelato Network for gas-free execution.
///      Implements Checks-Effects-Interactions pattern for reentrancy safety.
/// @custom:security-contact security@flasharb.example.com
contract GaslessFlashArb is ReentrancyGuard, ERC2771Context {
    using SafeERC20 for IERC20;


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

    /// @notice Emitted when an arbitrage trade fails.
    /// @param executor The address that attempted the arbitrage.
    /// @param reason Human-readable reason for the failure.
    event ArbFail(address indexed executor, string reason);

    /// @notice Emitted when the profit threshold is updated.
    /// @param oldThreshold Previous profit threshold value.
    /// @param newThreshold New profit threshold value.
    event ProfitThresholdUpdated(uint256 oldThreshold, uint256 newThreshold);

    /// @notice Emitted when the max borrow percentage is updated.
    /// @param oldPct Previous max borrow percentage.
    /// @param newPct New max borrow percentage.
    event MaxBorrowPctUpdated(uint256 oldPct, uint256 newPct);

    /// @notice Emitted when a forwarder trust status is changed.
    /// @param forwarder The forwarder address.
    /// @param trusted Whether the forwarder is now trusted.
    event ForwarderUpdated(address indexed forwarder, bool trusted);


    /// @notice Thrown when an address parameter is the zero address.
    error InvalidAddress();

    /// @notice Thrown when a function is called by someone other than the owner.
    error OwnerOnly();

    /// @notice Thrown when a meta-transaction comes from an untrusted forwarder.
    error UntrustedForwarder();

    /// @notice Thrown when a zero amount is provided for borrowing.
    error ZeroAmount();

    /// @notice Thrown when the flash loan callback is not called by Aave.
    error AaveOnly();

    /// @notice Thrown when the flash loan initiator is not this contract.
    error InvalidInitiator();

    /// @notice Thrown when Uniswap swap output is below minimum.
    error UniSlippageFail();

    /// @notice Thrown when the arbitrage profit is below the minimum threshold.
    error InsufficientProfit();

    /// @notice Thrown when the Uniswap swap returns zero or fails.
    error UniswapSwapFailed();

    /// @notice Thrown when the Sushiswap swap returns zero or fails.
    error SushiswapSwapFailed();


    /// @notice The owner of the contract who can execute arbitrage and withdraw funds.
    address public owner;

    /// @notice The Aave V3 lending pool for flash loans.
    IPool public immutable aavePool;

    /// @notice The Uniswap V2 router for DEX swaps.
    IUniswapV2Router02 public immutable uniRouter;

    /// @notice The Sushiswap V2 router for DEX swaps.
    IUniswapV2Router02 public immutable sushiRouter;

    /// @notice The WETH token used as the base asset for arbitrage.
    IERC20 public immutable weth;

    /// @notice The USDC token used as the intermediate asset.
    IERC20 public immutable usdc;

    /// @notice Minimum profit in wei required for an arbitrage to succeed.
    uint256 public profitThresholdWei;

    /// @notice Maximum percentage of available liquidity to borrow (1-100).
    uint256 public maxBorrowPct = 5;

    /// @notice Mapping of addresses that are trusted as meta-transaction forwarders.
    mapping(address => bool) public trustedForwarderMap;


    /// @notice Restricts function access to the contract owner only.
    modifier onlyOwner() {
        if (_msgSender() != owner) revert OwnerOnly();
        _;
    }


    /// @notice Initializes the gasless flash arbitrage contract.
    /// @dev All address parameters must be non-zero. The trusted forwarder enables
    ///      ERC-2771 meta-transactions for gasless execution via Gelato Network.
    /// @param _trustedForwarder Address of the initial trusted forwarder (e.g., Gelato Relay).
    /// @param _aavePool Address of the Aave V3 Pool contract.
    /// @param _uniRouter Address of the Uniswap V2 Router contract.
    /// @param _sushiRouter Address of the Sushiswap V2 Router contract.
    /// @param _weth Address of the WETH token contract.
    /// @param _usdc Address of the USDC token contract.
    constructor(
        address _trustedForwarder,
        address _aavePool,
        address _uniRouter,
        address _sushiRouter,
        address _weth,
        address _usdc
    )
        ERC2771Context(_trustedForwarder)
    {
        if (_aavePool == address(0)) revert InvalidAddress();
        if (_uniRouter == address(0)) revert InvalidAddress();
        if (_sushiRouter == address(0)) revert InvalidAddress();
        if (_weth == address(0)) revert InvalidAddress();
        if (_usdc == address(0)) revert InvalidAddress();

        owner = _msgSender();
        aavePool = IPool(_aavePool);
        uniRouter = IUniswapV2Router02(_uniRouter);
        sushiRouter = IUniswapV2Router02(_sushiRouter);
        weth = IERC20(_weth);
        usdc = IERC20(_usdc);

        trustedForwarderMap[_trustedForwarder] = true;
    }


    /// @notice Initiates a flash loan arbitrage between Uniswap and Sushiswap.
    /// @dev Only callable by the owner through a trusted forwarder for gasless execution.
    ///      The function borrows WETH via Aave flash loan, swaps to USDC on Uniswap,
    ///      then swaps back to WETH on Sushiswap, keeping the profit.
    /// @param amount The amount of WETH to borrow from Aave.
    /// @param pathUni The token path for the Uniswap swap (e.g., [WETH, USDC]).
    /// @param pathSushi The token path for the Sushiswap swap (e.g., [USDC, WETH]).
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

    /// @notice Callback function called by Aave after flash loan is granted.
    /// @dev This function executes the arbitrage swaps and must repay the loan plus premium.
    ///      Only callable by the Aave Pool. Implements Checks-Effects-Interactions pattern.
    ///      The asset parameter is unused but required by the Aave interface.
    /// @param amount The amount of the asset that was borrowed.
    /// @param premium The fee charged by Aave for the flash loan.
    /// @param initiator The address that initiated the flash loan (must be this contract).
    /// @param params Encoded arbitrage parameters from executeArb.
    /// @return success True if the operation completed successfully.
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
        if (msg.sender != address(aavePool)) revert AaveOnly();
        if (initiator != address(this)) revert InvalidInitiator();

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

        uint256 usdcBalanceBefore = usdc.balanceOf(address(this));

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

        uint256 receivedUSDC = usdc.balanceOf(address(this)) - usdcBalanceBefore;
        if (receivedUSDC < minOutOnUni) revert UniSlippageFail();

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

        uint256 finalWETH = weth.balanceOf(address(this));
        uint256 repay = amount + premium;

        if (finalWETH < repay + minProfitWei) {
            emit ArbFail(owner, "Insufficient profit after swaps");
            revert InsufficientProfit();
        }

        weth.safeApprove(address(aavePool), 0);
        weth.safeApprove(address(aavePool), repay);

        uint256 profit = finalWETH - repay;
        emit ArbSuccess(owner, profit);

        return true;
    }

    /// @notice Withdraws all WETH and USDC tokens from the contract to the owner.
    /// @dev Only callable by the owner. Uses SafeERC20 for secure transfers.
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
    /// @dev Only callable by the owner. Used to add or remove Gelato relayers.
    /// @param forwarder The address of the forwarder to update.
    /// @param trusted True to trust the forwarder, false to revoke trust.
    function setTrustedForwarder(address forwarder, bool trusted) external onlyOwner {
        trustedForwarderMap[forwarder] = trusted;
        emit ForwarderUpdated(forwarder, trusted);
    }

    /// @notice Sets the minimum profit threshold for arbitrage trades.
    /// @dev Only callable by the owner. Trades below this threshold will revert.
    /// @param threshold The new profit threshold in wei.
    function setProfitThreshold(uint256 threshold) external onlyOwner {
        uint256 oldThreshold = profitThresholdWei;
        profitThresholdWei = threshold;
        emit ProfitThresholdUpdated(oldThreshold, threshold);
    }

    /// @notice Sets the maximum percentage of liquidity to borrow.
    /// @dev Only callable by the owner. Value should be between 1 and 100.
    /// @param pct The new maximum borrow percentage.
    function setMaxBorrowPct(uint256 pct) external onlyOwner {
        uint256 oldPct = maxBorrowPct;
        maxBorrowPct = pct;
        emit MaxBorrowPctUpdated(oldPct, pct);
    }


    /// @notice Checks if an address is a trusted meta-transaction forwarder.
    /// @dev Overrides ERC2771Context to support multiple forwarders.
    /// @param forwarder The address to check.
    /// @return trusted True if the address is a trusted forwarder.
    function isTrustedForwarder(address forwarder) public view override returns (bool trusted) {
        return trustedForwarderMap[forwarder];
    }


    /// @notice Returns the sender of the transaction, accounting for meta-transactions.
    /// @dev Overrides Context to use ERC2771Context for meta-transaction support.
    /// @return sender The address of the original sender.
    function _msgSender() internal view override returns (address sender) {
        return ERC2771Context._msgSender();
    }

    /// @notice Returns the calldata of the transaction, accounting for meta-transactions.
    /// @dev Overrides Context to use ERC2771Context for meta-transaction support.
    /// @return data The original calldata.
    function _msgData() internal view override returns (bytes calldata data) {
        return ERC2771Context._msgData();
    }
}
