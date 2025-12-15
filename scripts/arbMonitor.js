require('dotenv').config();
const { GelatoRelay } = require('@gelatonetwork/relay-sdk');
const ethers = require('ethers');

function getRpcUrl() {
  if (process.env.BSC_RPC) {
    return process.env.BSC_RPC;
  }
  let rpc = process.env.ALCHEMY_RPC || '';
  if (!rpc.startsWith('http')) {
    rpc = 'https://eth-mainnet.g.alchemy.com/v2/' + rpc;
  }
  return rpc;
}

const provider = new ethers.providers.JsonRpcProvider(getRpcUrl());
const wallet = new ethers.Wallet(process.env.PRIVATE_KEY, provider);

const contractAddress = process.env.CONTRACT_ADDRESS;
const WETH = process.env.WETH;
const USDC = process.env.USDC;
const UNI_ROUTER = process.env.UNI_ROUTER;
const SUSHI_ROUTER = process.env.SUSHI_ROUTER;

const ROUTER_ABI = [
  'function getAmountsOut(uint amountIn, address[] calldata path) external view returns (uint[] memory amounts)'
];

const CONTRACT_ABI = [
  'function executeArb(uint256,address[],address[],uint256,uint256,uint256,uint256)'
];

async function checkArbitrageOpportunity(amountWeth) {
  const uniRouter = new ethers.Contract(UNI_ROUTER, ROUTER_ABI, provider);
  const sushiRouter = new ethers.Contract(SUSHI_ROUTER, ROUTER_ABI, provider);
  
  const pathWethToUsdc = [WETH, USDC];
  const pathUsdcToWeth = [USDC, WETH];
  
  try {
    // Check Uniswap WETH -> USDC
    const uniAmounts = await uniRouter.getAmountsOut(amountWeth, pathWethToUsdc);
    const usdcFromUni = uniAmounts[1];
    
    // Check Sushiswap USDC -> WETH
    const sushiAmounts = await sushiRouter.getAmountsOut(usdcFromUni, pathUsdcToWeth);
    const wethFromSushi = sushiAmounts[1];
    
    // Calculate profit (accounting for 0.09% flash loan fee)
    const flashLoanFee = amountWeth.mul(9).div(10000);
    const totalCost = amountWeth.add(flashLoanFee);
    const profit = wethFromSushi.sub(totalCost);
    
    return {
      amountIn: amountWeth,
      usdcOut: usdcFromUni,
      wethBack: wethFromSushi,
      profit: profit,
      isProfitable: profit.gt(0),
      profitPercent: profit.mul(10000).div(amountWeth).toNumber() / 100
    };
  } catch (e) {
    console.error('Error checking opportunity:', e.message);
    return null;
  }
}

async function executeArbitrage(opportunity) {
  if (!process.env.GELATO_API_KEY) {
    console.log('GELATO_API_KEY not set - cannot execute gasless transaction');
    return;
  }

  const contract = new ethers.Contract(contractAddress, CONTRACT_ABI, wallet);
  const relay = new GelatoRelay();

  const deadline = Math.floor(Date.now() / 1000) + 300; // 5 min deadline
  const minProfit = opportunity.profit.mul(90).div(100); // Accept 90% of expected profit (slippage)
  
  // Set minimum outputs with 1% slippage
  const minUsdcOut = opportunity.usdcOut.mul(99).div(100);
  const minWethBack = opportunity.wethBack.mul(99).div(100);

  const callData = contract.interface.encodeFunctionData('executeArb', [
    opportunity.amountIn,
    [WETH, USDC],
    [USDC, WETH],
    minUsdcOut,
    minWethBack,
    deadline,
    minProfit
  ]);

  const request = {
    chainId: 1,
    target: contractAddress,
    data: callData,
    user: wallet.address
  };

  try {
    console.log('Submitting gasless arbitrage transaction...');
    const signedResp = await relay.sponsoredCallERC2771(request, wallet, process.env.GELATO_API_KEY);
    console.log('Submitted! Task ID:', signedResp.taskId || signedResp);
    return signedResp;
  } catch (err) {
    console.error('Relay error:', err.message);
    return null;
  }
}

async function main() {
  console.log('='.repeat(60));
  console.log('Gasless Flash Arbitrage Monitor (BSC)');
  console.log('PancakeSwap <-> BiSwap | WBNB <-> USDT');
  console.log('='.repeat(60));
  
  if (!contractAddress) {
    console.error('CONTRACT_ADDRESS not set');
    return;
  }
  if (!process.env.PRIVATE_KEY) {
    console.error('PRIVATE_KEY not set');
    return;
  }
  
  console.log('Contract:', contractAddress);
  console.log('Wallet:', wallet.address);
  
  // Check wallet balance
  const balance = await provider.getBalance(wallet.address);
  console.log('Wallet BNB:', ethers.utils.formatEther(balance));
  console.log('');

  // Test amounts to check (in ETH)
  const testAmounts = ['0.1', '0.5', '1', '2', '5', '10', '50', '100'];
  
  console.log('Scanning for arbitrage opportunities...');
  console.log('');

  let bestOpportunity = null;
  
  for (const amount of testAmounts) {
    const amountWei = ethers.utils.parseEther(amount);
    const opp = await checkArbitrageOpportunity(amountWei);
    
    if (opp) {
      const profitStr = opp.isProfitable ? 
        `+${ethers.utils.formatEther(opp.profit)} (${opp.profitPercent}%)` :
        `${ethers.utils.formatEther(opp.profit)} (${opp.profitPercent}%)`;
      
      console.log(`${amount} BNB -> ${ethers.utils.formatUnits(opp.usdcOut, 18)} USDT -> ${ethers.utils.formatEther(opp.wethBack)} BNB | Profit: ${profitStr}`);
      
      if (opp.isProfitable && (!bestOpportunity || opp.profit.gt(bestOpportunity.profit))) {
        bestOpportunity = opp;
      }
    }
  }

  console.log('');
  
  if (bestOpportunity) {
    console.log('PROFITABLE OPPORTUNITY FOUND!');
    console.log(`Best: ${ethers.utils.formatEther(bestOpportunity.amountIn)} ETH -> ${ethers.utils.formatEther(bestOpportunity.profit)} ETH profit`);
    
    // Ask before executing
    console.log('');
    console.log('To execute this arbitrage, the monitor would need GELATO_API_KEY with sponsored balance.');
    console.log('The transaction would be gasless - no ETH needed from your wallet.');
    
    // Uncomment below to auto-execute when profitable:
    // await executeArbitrage(bestOpportunity);
  } else {
    console.log('No profitable arbitrage opportunities found at current prices.');
    console.log('This is normal - profitable opportunities are rare and quickly captured by bots.');
    console.log('');
    console.log('The contract is deployed and ready. When prices diverge between Uniswap');
    console.log('and Sushiswap, you can execute arbitrage gaslessly via Gelato Relay.');
  }
}

main().catch(console.error);
