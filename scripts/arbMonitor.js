require('dotenv').config();
const { GelatoRelay } = require('@gelatonetwork/relay-sdk');
const ethers = require('ethers');

const provider = new ethers.providers.JsonRpcProvider(process.env.ALCHEMY_RPC);
const wallet = new ethers.Wallet(process.env.PRIVATE_KEY || ethers.Wallet.createRandom().privateKey, provider);

const contractAddress = process.env.CONTRACT_ADDRESS || '';

async function main() {
  if (!process.env.GELATO_API_KEY) {
    console.log('Set GELATO_API_KEY in .env to use relay.');
    return;
  }
  if (!contractAddress) {
    console.log('Set CONTRACT_ADDRESS in .env to your deployed contract.');
    return;
  }
  if (!process.env.WETH || !process.env.USDC) {
    console.log('Set WETH and USDC addresses in .env.');
    return;
  }

  const abi = [
    'function executeArb(uint256,address[],address[],uint256,uint256,uint256,uint256)'
  ];
  const contract = new ethers.Contract(contractAddress, abi, wallet);
  const relay = new GelatoRelay();

  console.log('Stub monitor started. Replace with your strategy logic.');

  const amount = ethers.utils.parseEther('1');
  const pathUni = [process.env.WETH, process.env.USDC];
  const pathSushi = [process.env.USDC, process.env.WETH];
  const deadline = Math.floor(Date.now() / 1000) + 60;
  const minProfit = ethers.utils.parseEther('0.01');

  const callData = contract.interface.encodeFunctionData('executeArb', [
    amount,
    pathUni,
    pathSushi,
    0,
    0,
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
    const signedResp = await relay.sponsoredCallERC2771(request, wallet, process.env.GELATO_API_KEY);
    console.log('Submitted sponsored call:', signedResp.taskId || signedResp);
  } catch (err) {
    console.error('Relay error', err);
  }
}

main();
