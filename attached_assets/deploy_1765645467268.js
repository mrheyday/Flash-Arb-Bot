require('dotenv').config();
const hre = require('hardhat');

async function main() {
  const [deployer] = await hre.ethers.getSigners();
  console.log('Deploying with', deployer.address);

  const Gasless = await hre.ethers.getContractFactory('GaslessFlashArb');
  const gasless = await Gasless.deploy(
    process.env.GELATO_FORWARDER || '0x0000000000000000000000000000000000000000',
    process.env.AAVE_POOL || '0x0000000000000000000000000000000000000000',
    process.env.UNI_ROUTER || '0x0000000000000000000000000000000000000000',
    process.env.SUSHI_ROUTER || '0x0000000000000000000000000000000000000000',
    process.env.WETH || '0x0000000000000000000000000000000000000000',
    process.env.USDC || '0x0000000000000000000000000000000000000000'
  );
  await gasless.deployed();
  console.log('GaslessFlashArb deployed to', gasless.address);
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
