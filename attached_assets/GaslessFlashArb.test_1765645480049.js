const { expect } = require("chai");
const { ethers } = require("hardhat");

describe("GaslessFlashArb - basic", function () {
  it("deploys and sets owner", async function () {
    const [acct] = await ethers.getSigners();
    const MockPool = await ethers.getContractFactory("MockAavePool");
    const mockPool = await MockPool.deploy();
    await mockPool.deployed();

    const MockToken = await ethers.getContractFactory("MockERC20");
    const weth = await MockToken.deploy("WETH", "WETH");
    const usdc = await MockToken.deploy("USDC", "USDC");

    const Router = await ethers.getContractFactory("MockRouter");
    const uni = await Router.deploy();
    const sushi = await Router.deploy();

    const Gasless = await ethers.getContractFactory("GaslessFlashArb");
    const gasless = await Gasless.deploy(acct.address, mockPool.address, uni.address, sushi.address, weth.address, usdc.address);
    await gasless.deployed();

    expect(await gasless.owner()).to.equal(acct.address);
  });
});
