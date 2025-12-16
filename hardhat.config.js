require('dotenv').config();
require('@nomiclabs/hardhat-ethers');
require('@nomicfoundation/hardhat-chai-matchers');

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

module.exports = {
  solidity: {
    version: "0.8.20",
    settings: {
      optimizer: {
        enabled: true,
        runs: 200
      },
      viaIR: true
    }
  },
  networks: {
    hardhat: {
      // forking: process.env.ALCHEMY_RPC && process.env.ALCHEMY_RPC.length > 0 ? {
      //   url: getRpcUrl(),
      //   blockNumber: process.env.FORK_BLOCK ? parseInt(process.env.FORK_BLOCK) : undefined
      // } : undefined
    },
    /*
    mainnet: {
      url: getRpcUrl(),
      accounts: process.env.PRIVATE_KEY && process.env.PRIVATE_KEY.length > 0 ? [process.env.PRIVATE_KEY] : undefined
    },
    bsc: {
      url: process.env.BSC_RPC || 'https://rpc.48.club',
      chainId: 56,
      accounts: process.env.PRIVATE_KEY && process.env.PRIVATE_KEY.length > 0 ? [process.env.PRIVATE_KEY] : undefined
    }
    */
  },
  paths: {
    sources: "./contracts",
    tests: "./test",
    cache: "./cache",
    artifacts: "./artifacts"
  }
};
