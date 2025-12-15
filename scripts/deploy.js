require('dotenv').config();
const hre = require('hardhat');

function getRpcUrl() {
  let rpc = process.env.ALCHEMY_RPC || '';
  if (!rpc.startsWith('http')) {
    rpc = 'https://eth-mainnet.g.alchemy.com/v2/' + rpc;
  }
  return rpc;
}

async function main() {
  const [deployer] = await hre.ethers.getSigners();
  console.log('Deploying with', deployer.address);

  const gelatoForwarder = process.env.GELATO_FORWARDER;
  const aavePool = process.env.AAVE_POOL;
  const uniRouter = process.env.UNI_ROUTER;
  const sushiRouter = process.env.SUSHI_ROUTER;
  const weth = process.env.WETH;
  const usdc = process.env.USDC;

  const zeroAddress = '0x0000000000000000000000000000000000000000';

  if (!gelatoForwarder || gelatoForwarder === zeroAddress) {
    throw new Error('GELATO_FORWARDER is required and cannot be zero address');
  }
  if (!aavePool || aavePool === zeroAddress) {
    throw new Error('AAVE_POOL is required and cannot be zero address');
  }
  if (!uniRouter || uniRouter === zeroAddress) {
    throw new Error('UNI_ROUTER is required and cannot be zero address');
  }
  if (!sushiRouter || sushiRouter === zeroAddress) {
    throw new Error('SUSHI_ROUTER is required and cannot be zero address');
  }
  if (!weth || weth === zeroAddress) {
    throw new Error('WETH is required and cannot be zero address');
  }
  if (!usdc || usdc === zeroAddress) {
    throw new Error('USDC is required and cannot be zero address');
  }

  console.log('Configuration:');
  console.log('  GELATO_FORWARDER:', gelatoForwarder);
  console.log('  AAVE_POOL:', aavePool);
  console.log('  UNI_ROUTER:', uniRouter);
  console.log('  SUSHI_ROUTER:', sushiRouter);
  console.log('  WETH:', weth);
  console.log('  USDC:', usdc);

  const Gasless = await hre.ethers.getContractFactory('GaslessFlashArb');
  const gasless = await Gasless.deploy(
    gelatoForwarder,
    aavePool,
    uniRouter,
    sushiRouter,
    weth,
    usdc
  );
  await gasless.deployed();
  console.log('GaslessFlashArb deployed to', gasless.address);
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
