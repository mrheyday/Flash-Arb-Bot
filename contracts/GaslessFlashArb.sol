// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/security/ReentrancyGuard.sol";
import {ERC2771Context} from "@openzeppelin/contracts/metatx/ERC2771Context.sol";

interface IPool {
    function flashLoanSimple(
        address receiverAddress,
        address asset,
        uint256 amount,
        bytes calldata params,
        uint16 referralCode
    ) external;
}

interface IUniswapV2Router02 {
    function swapExactTokensForTokens(
        uint amountIn,
        uint amountOutMin,
        address[] calldata path,
        address to,
        uint deadline
    ) external returns (uint[] memory amounts);
}

contract GaslessFlashArb is ReentrancyGuard, ERC2771Context {
    using SafeERC20 for IERC20;

    /// @notice The owner of the contract.
    address public owner;
    /// @notice The Aave V2 lending pool.
    IPool public immutable aavePool;
    /// @notice The Uniswap V2 router.
    IUniswapV2Router02 public immutable uniRouter;
    /// @notice The Sushiswap V2 router.
    IUniswapV2Router02 public immutable sushiRouter;
    /// @notice The WETH token contract.
    IERC20 public immutable weth;
    /// @notice The USDC token contract.
    IERC20 public immutable usdc;

    /// @notice The minimum profit required for an arbitrage to be considered successful.
    uint256 public profitThresholdWei;
    /// @notice The maximum percentage of the balance to borrow.
    uint256 public maxBorrowPct = 5;
    /// @notice A mapping of trusted forwarders for meta-transactions.
    mapping(address => bool) public trustedForwarderMap;

    /// @notice Emitted when an arbitrage attempt is made.
    /// @param owner The address of the user who initiated the arbitrage.
    /// @param amount The amount of WETH borrowed.
    /// @param minProfit The minimum profit required for the arbitrage.
    event ArbAttempt(address indexed owner, uint256 amount, uint256 minProfit);

    /// @notice Emitted when an arbitrage is successful.
    /// @param owner The address of the user who initiated the arbitrage.
    /// @param profit The profit made from the arbitrage.
    event ArbSuccess(address indexed owner, uint256 profit);

    /// @notice Emitted when an arbitrage fails.
    /// @param owner The address of the user who initiated the arbitrage.
    /// @param reason The reason for the failure.
    event ArbFail(address indexed owner, string reason);

    error InvalidAddress();
    error OwnerOnly();
    error UntrustedForwarder();
    error ZeroAmount();
    error AaveOnly();
    error InvalidInitiator();
    error UniSlippageFail();
    error InsufficientProfit();
    error UniswapSwapFailed();
    error SushiswapSwapFailed();

    /**
     * @notice Constructor for the GaslessFlashArb contract.
     * @param _trustedForwarder The address of the trusted forwarder for meta-transactions.
     * @param _aavePool The address of the Aave V2 lending pool.
     * @param _uniRouter The address of the Uniswap V2 router.
     * @param _sushiRouter The address of the Sushiswap V2 router.
     * @param _weth The address of the WETH token contract.
     * @param _usdc The address of the USDC token contract.
     */
    constructor(
        address _trustedForwarder,
        address _aavePool,
        address _uniRouter,
        address _sushiRouter,
        address _weth,
        address _usdc
    ) ERC2771Context(_trustedForwarder) {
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

    modifier onlyOwner() {
        if (_msgSender() != owner) revert OwnerOnly();
        _;
    }

    /**
     * @notice Checks if an address is a trusted forwarder.
     * @param f The address to check.
     * @return bool True if the address is a trusted forwarder, false otherwise.
     */
    function isTrustedForwarder(address f) public view override returns (bool) {
        return trustedForwarderMap[f];
    }

    /**
     * @notice Executes an arbitrage trade.
     * @dev This function can only be called by the owner through a trusted forwarder for gasless transactions.
     * @param amount The amount of WETH to borrow.
     * @param pathUni The path for the swap on Uniswap.
     * @param pathSushi The path for the swap on Sushiswap.
     * @param minOutOnUni The minimum amount of tokens to receive from the Uniswap swap.
     * @param minOutOnSushi The minimum amount of tokens to receive from the Sushiswap swap.
     * @param deadline The deadline for the swaps.
     * @param minProfitWei The minimum profit required for the arbitrage.
     */
    function executeArb(
        uint256 amount,
        address[] calldata pathUni,
        address[] calldata pathSushi,
        uint256 minOutOnUni,
        uint256 minOutOnSushi,
        uint256 deadline,
        uint256 minProfitWei
    ) external nonReentrant {
        if (!isTrustedForwarder(msg.sender)) revert UntrustedForwarder();
        if (_msgSender() != owner) revert OwnerOnly();
        if (amount == 0) revert ZeroAmount();

        emit ArbAttempt(_msgSender(), amount, minProfitWei);

        bytes memory data = abi.encode(amount, pathUni, pathSushi, minOutOnUni, minOutOnSushi, deadline, minProfitWei);
        aavePool.flashLoanSimple(address(this), address(weth), amount, data, 0);
    }

    /**
     * @notice This function is called by the Aave V2 lending pool after the flash loan is made.
     * @dev It executes the arbitrage swaps and repays the flash loan.
     * @param asset The address of the token that was borrowed.
     * @param amount The amount of the token that was borrowed.
     * @param premium The fee for the flash loan.
     * @param initiator The address that initiated the flash loan.
     * @param params The encoded parameters for the arbitrage.
     * @return bool True if the operation was successful.
     */
    function executeOperation(
        address asset,
        uint256 amount,
        uint256 premium,
        address initiator,
        bytes calldata params
    ) external returns (bool) {
        if (msg.sender != address(aavePool)) revert AaveOnly();
        if (initiator != address(this)) revert InvalidInitiator();

        (uint256 borrowAmount, address[] memory pathUni, address[] memory pathSushi, uint256 minOutOnUni, uint256 minOutOnSushi, uint256 deadline, uint256 minProfitWei) =
            abi.decode(params, (uint256, address[], address[], uint256, uint256, uint256, uint256));

        uint256 wethBalanceBefore = weth.balanceOf(address(this));
        uint256 usdcBalanceBefore = usdc.balanceOf(address(this));

        weth.safeApprove(address(uniRouter), 0);
        weth.safeApprove(address(uniRouter), borrowAmount);
        uint[] memory amounts = uniRouter.swapExactTokensForTokens(borrowAmount, minOutOnUni, pathUni, address(this), deadline);
        if (amounts.length == 0 || amounts[amounts.length - 1] == 0) revert UniswapSwapFailed();

        uint256 receivedUSDC = usdc.balanceOf(address(this)) - usdcBalanceBefore;
        if (receivedUSDC < minOutOnUni) revert UniSlippageFail();

        usdc.safeApprove(address(sushiRouter), 0);
        usdc.safeApprove(address(sushiRouter), receivedUSDC);
        amounts = sushiRouter.swapExactTokensForTokens(receivedUSDC, minOutOnSushi, pathSushi, address(this), deadline);
        if (amounts.length == 0 || amounts[amounts.length - 1] == 0) revert SushiswapSwapFailed();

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

    /**
     * @notice Withdraws all WETH and USDC from the contract.
     * @dev Can only be called by the owner.
     */
    function withdraw() external onlyOwner {
        uint256 wBal = weth.balanceOf(address(this));
        if (wBal > 0) weth.safeTransfer(owner, wBal);
        uint256 uBal = usdc.balanceOf(address(this));
        if (uBal > 0) usdc.safeTransfer(owner, uBal);
    }

    /**
     * @notice Sets a new trusted forwarder.
     * @dev Can only be called by the owner.
     * @param f The address of the new trusted forwarder.
     * @param ok True to trust, false to untrust.
     */
    function setTrustedForwarder(address f, bool ok) external onlyOwner { trustedForwarderMap[f] = ok; }

    /**
     * @notice Sets the minimum profit threshold.
     * @dev Can only be called by the owner.
     * @param v The new profit threshold in wei.
     */
    function setProfitThreshold(uint256 v) external onlyOwner { profitThresholdWei = v; }

    /**
     * @notice Sets the maximum borrow percentage.
     * @dev Can only be called by the owner.
     * @param v The new maximum borrow percentage.
     */
    function setMaxBorrowPct(uint256 v) external onlyOwner { maxBorrowPct = v; }

    function _msgSender() internal view override returns (address) {
        return ERC2771Context._msgSender();
    }

    function _msgData() internal view override returns (bytes calldata) {
        return ERC2771Context._msgData();
    }
}
