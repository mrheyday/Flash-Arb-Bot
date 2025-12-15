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

const CHAIN_ID = process.env.BSC_RPC ? 56 : 1;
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

const relay = new GelatoRelay();

async function checkArbitrageOpportunity(amountWeth) {
  const uniRouter = new ethers.Contract(UNI_ROUTER, ROUTER_ABI, provider);
  const sushiRouter = new ethers.Contract(SUSHI_ROUTER, ROUTER_ABI, provider);
  
  const pathWethToUsdc = [WETH, USDC];
  const pathUsdcToWeth = [USDC, WETH];
  
  try {
    const uniAmounts = await uniRouter.getAmountsOut(amountWeth, pathWethToUsdc);
    const usdcFromUni = uniAmounts[1];
    
    const sushiAmounts = await sushiRouter.getAmountsOut(usdcFromUni, pathUsdcToWeth);
    const wethFromSushi = sushiAmounts[1];
    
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
    return null;
  }
}

async function executeArbitrageGelato(opportunity) {
  const contract = new ethers.Contract(contractAddress, CONTRACT_ABI, wallet);

  const deadline = Math.floor(Date.now() / 1000) + 300;
  const minProfit = opportunity.profit.mul(80).div(100);
  const minUsdcOut = opportunity.usdcOut.mul(98).div(100);
  const minWethBack = opportunity.wethBack.mul(98).div(100);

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
    chainId: CHAIN_ID,
    target: contractAddress,
    data: callData,
    user: wallet.address
  };

  try {
    console.log('Executing via Gelato Relay (gasless)...');
    const signedResp = await relay.sponsoredCallERC2771(request, wallet, process.env.GELATO_API_KEY);
    console.log('Submitted! Task ID:', signedResp.taskId || JSON.stringify(signedResp));
    return signedResp;
  } catch (err) {
    console.error('Gelato error:', err.message);
    return null;
  }
}

async function scanOnce() {
  const testAmounts = ['1', '5', '10', '50', '100', '500'];
  let bestOpportunity = null;
  
  for (const amount of testAmounts) {
    const amountWei = ethers.utils.parseEther(amount);
    const opp = await checkArbitrageOpportunity(amountWei);
    
    if (opp && opp.isProfitable) {
      if (!bestOpportunity || opp.profit.gt(bestOpportunity.profit)) {
        bestOpportunity = opp;
      }
    }
  }
  
  return bestOpportunity;
}

async function main() {
  console.log('='.repeat(60));
  console.log('BSC Gasless Flash Arbitrage Monitor');
  console.log('PancakeSwap <-> BiSwap | WBNB <-> USDT');
  console.log('Using Gelato Relay for gasless execution');
  console.log('='.repeat(60));
  
  if (!contractAddress) {
    console.error('CONTRACT_ADDRESS not set');
    return;
  }
  if (!process.env.GELATO_API_KEY) {
    console.error('GELATO_API_KEY not set');
    return;
  }
  
  console.log('Contract:', contractAddress);
  console.log('Chain ID:', CHAIN_ID);
  console.log('Wallet:', wallet.address);
  console.log('');
  
  let scanCount = 0;
  const SCAN_INTERVAL = 3000;
  
  console.log(`Scanning every ${SCAN_INTERVAL/1000}s for arbitrage opportunities...`);
  console.log('Will auto-execute via Gelato when profitable opportunity found.');
  console.log('');

  while (true) {
    scanCount++;
    const timestamp = new Date().toISOString().slice(11, 19);
    
    try {
      const opportunity = await scanOnce();
      
      if (opportunity) {
        const profitBNB = ethers.utils.formatEther(opportunity.profit);
        console.log(`[${timestamp}] FOUND! ${ethers.utils.formatEther(opportunity.amountIn)} BNB -> +${profitBNB} BNB (${opportunity.profitPercent}%)`);
        
        const result = await executeArbitrageGelato(opportunity);
        if (result) {
          console.log('Arbitrage submitted successfully!');
        }
      } else {
        if (scanCount % 20 === 0) {
          console.log(`[${timestamp}] Scan #${scanCount} - No profitable opportunities`);
        }
      }
    } catch (e) {
      console.error(`[${timestamp}] Scan error:`, e.message);
    }
    
    await new Promise(r => setTimeout(r, SCAN_INTERVAL));
  }
}

main().catch(console.error);
