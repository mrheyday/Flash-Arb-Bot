const { expect } = require("chai");
const { ethers } = require("hardhat");

describe("GaslessFlashArb", function () {
  let owner, other, forwarder;
  let weth, usdc;
  let mockPool, uniRouter, sushiRouter;
  let gasless;

  beforeEach(async function () {
    [owner, other, forwarder] = await ethers.getSigners();

    const MockToken = await ethers.getContractFactory("MockERC20");
    weth = await MockToken.deploy("WETH", "WETH");
    usdc = await MockToken.deploy("USDC", "USDC");

    const MockPool = await ethers.getContractFactory("MockAavePool");
    mockPool = await MockPool.deploy();

    const MockRouter = await ethers.getContractFactory("MockRouter");
    uniRouter = await MockRouter.deploy();
    sushiRouter = await MockRouter.deploy();

    await weth.mint(mockPool.address, ethers.utils.parseEther("10000"));
    await usdc.mint(uniRouter.address, ethers.utils.parseEther("10000"));
    await weth.mint(sushiRouter.address, ethers.utils.parseEther("10000"));

    const Gasless = await ethers.getContractFactory("GaslessFlashArb");
    gasless = await Gasless.deploy(
      forwarder.address,
      mockPool.address,
      uniRouter.address,
      sushiRouter.address,
      weth.address,
      usdc.address
    );
    await gasless.deployed();
  });

  describe("Deployment", function () {
    it("sets owner correctly", async function () {
      expect(await gasless.owner()).to.equal(owner.address);
    });

    it("sets trusted forwarder", async function () {
      expect(await gasless.isTrustedForwarder(forwarder.address)).to.be.true;
    });

    it("reverts on zero address for critical params", async function () {
      const Gasless = await ethers.getContractFactory("GaslessFlashArb");
      await expect(
        Gasless.deploy(
          owner.address,
          ethers.constants.AddressZero,
          uniRouter.address,
          sushiRouter.address,
          weth.address,
          usdc.address
        )
      ).to.be.revertedWith("Invalid aavePool");
    });
  });

  describe("Admin functions", function () {
    it("owner can set profit threshold", async function () {
      await gasless.setProfitThreshold(100);
      expect(await gasless.profitThresholdWei()).to.equal(100);
    });

    it("non-owner cannot set profit threshold", async function () {
      await expect(
        gasless.connect(other).setProfitThreshold(100)
      ).to.be.revertedWith("Owner only");
    });

    it("owner can add/remove trusted forwarder", async function () {
      await gasless.setTrustedForwarder(other.address, true);
      expect(await gasless.isTrustedForwarder(other.address)).to.be.true;
      
      await gasless.setTrustedForwarder(other.address, false);
      expect(await gasless.isTrustedForwarder(other.address)).to.be.false;
    });
  });

  describe("Withdraw", function () {
    it("owner can withdraw tokens", async function () {
      await weth.mint(gasless.address, ethers.utils.parseEther("10"));
      await usdc.mint(gasless.address, ethers.utils.parseEther("10"));

      const wethBefore = await weth.balanceOf(owner.address);
      const usdcBefore = await usdc.balanceOf(owner.address);

      await gasless.withdraw();

      const wethAfter = await weth.balanceOf(owner.address);
      const usdcAfter = await usdc.balanceOf(owner.address);

      expect(wethAfter.sub(wethBefore)).to.equal(ethers.utils.parseEther("10"));
      expect(usdcAfter.sub(usdcBefore)).to.equal(ethers.utils.parseEther("10"));
    });

    it("non-owner cannot withdraw", async function () {
      await expect(gasless.connect(other).withdraw()).to.be.revertedWith("Owner only");
    });
  });
});
