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

    address public owner;
    IPool public immutable aavePool;
    IUniswapV2Router02 public immutable uniRouter;
    IUniswapV2Router02 public immutable sushiRouter;
    IERC20 public immutable weth;
    IERC20 public immutable usdc;

    uint256 public profitThresholdWei; // minimal profit required per arb
    uint256 public maxBorrowPct = 5; // percent of pool TVL
    mapping(address => bool) public trustedForwarderMap;

    event ArbAttempt(address indexed owner, uint256 amount, uint256 minProfit);
    event ArbSuccess(address indexed owner, uint256 profit);
    event ArbFail(address indexed owner, string reason);

    constructor(
        address _trustedForwarder,
        address _aavePool,
        address _uniRouter,
        address _sushiRouter,
        address _weth,
        address _usdc
    ) ERC2771Context(_trustedForwarder) {
        owner = _msgSender();
        aavePool = IPool(_aavePool);
        uniRouter = IUniswapV2Router02(_uniRouter);
        sushiRouter = IUniswapV2Router02(_sushiRouter);
        weth = IERC20(_weth);
        usdc = IERC20(_usdc);

        trustedForwarderMap[_trustedForwarder] = true;
    }

    modifier onlyOwner() {
        require(_msgSender() == owner, "Owner only");
        _;
    }

    function isTrustedForwarder(address f) public view returns (bool) {
        return trustedForwarderMap[f];
    }

    // entrypoint called via ERC-2771 forwarder
    function executeArb(
        uint256 amount,
        address[] calldata pathUni,
        address[] calldata pathSushi,
        uint256 minOutOnUni,
        uint256 minOutOnSushi,
        uint256 deadline,
        uint256 minProfitWei
    ) external nonReentrant {
        require(isTrustedForwarder(msg.sender), "Untrusted forwarder");
        require(_msgSender() == owner, "Owner only (meta-tx)");
        require(amount > 0, "Zero amount");

        emit ArbAttempt(_msgSender(), amount, minProfitWei);

        bytes memory data = abi.encode(amount, pathUni, pathSushi, minOutOnUni, minOutOnSushi, deadline, minProfitWei);
        aavePool.flashLoanSimple(address(this), address(weth), amount, data, 0);
    }

    // Aave flash loan receiver callback
    function executeOperation(
        address asset,
        uint256 amount,
        uint256 premium,
        address initiator,
        bytes calldata params
    ) external returns (bool) {
        require(msg.sender == address(aavePool), "Aave only");

        (uint256 borrowAmount, address[] memory pathUni, address[] memory pathSushi, uint256 minOutOnUni, uint256 minOutOnSushi, uint256 deadline, uint256 minProfitWei) =
            abi.decode(params, (uint256, address[], address[], uint256, uint256, uint256, uint256));

        // Approve & swap on Uni
        weth.safeApprove(address(uniRouter), 0);
        weth.safeApprove(address(uniRouter), borrowAmount);
        uniRouter.swapExactTokensForTokens(borrowAmount, minOutOnUni, pathUni, address(this), deadline);

        uint256 receivedUSDC = usdc.balanceOf(address(this));
        require(receivedUSDC >= minOutOnUni, "Uni slippage fail");

        // Swap back on Sushi
        usdc.safeApprove(address(sushiRouter), 0);
        usdc.safeApprove(address(sushiRouter), receivedUSDC);
        sushiRouter.swapExactTokensForTokens(receivedUSDC, minOutOnSushi, pathSushi, address(this), deadline);

        uint256 finalWETH = weth.balanceOf(address(this));
        uint256 repay = amount + premium;
        if (finalWETH < repay + minProfitWei) {
            emit ArbFail(owner, "Insufficient profit after swaps");
            revert("Insufficient profit");
        }

        // approve repay
        weth.safeApprove(address(aavePool), 0);
        weth.safeApprove(address(aavePool), repay);

        uint256 profit = finalWETH - repay;
        emit ArbSuccess(owner, profit);

        return true;
    }

    // Owner withdraw (profit)
    function withdraw() external onlyOwner {
        uint256 wBal = weth.balanceOf(address(this));
        if (wBal > 0) weth.safeTransfer(owner, wBal);
        uint256 uBal = usdc.balanceOf(address(this));
        if (uBal > 0) usdc.safeTransfer(owner, uBal);
    }

    // admin helpers
    function setTrustedForwarder(address f, bool ok) external onlyOwner { trustedForwarderMap[f] = ok; }
    function setProfitThreshold(uint256 v) external onlyOwner { profitThresholdWei = v; }
    function setMaxBorrowPct(uint256 v) external onlyOwner { maxBorrowPct = v; }

    // override _msgSender/_msgData via ERC2771Context (already inherited)
    function _msgSender() internal view override(Context, ERC2771Context) returns (address) {
        return ERC2771Context._msgSender();
    }
    function _msgData() internal view override(Context, ERC2771Context) returns (bytes calldata) {
        return ERC2771Context._msgData();
    }
}
