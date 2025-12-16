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
      ).to.be.revertedWithCustomError(Gasless, "InvalidAddress");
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
      ).to.be.revertedWithCustomError(gasless, "OwnerOnly");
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
      await expect(gasless.connect(other).withdraw()).to.be.revertedWithCustomError(gasless, "OwnerOnly");
    });
  });

  describe("Arbitrage Execution", function () {
    // Helper to create meta-tx calldata with appended sender address (ERC2771)
    async function executeArbAsForwarder(originalSender, args) {
      const iface = gasless.interface;
      const calldata = iface.encodeFunctionData("executeArb", args);
      // Append original sender address (20 bytes) for ERC2771
      const metaTxData = calldata + originalSender.slice(2).toLowerCase();
      return forwarder.sendTransaction({
        to: gasless.address,
        data: metaTxData
      });
    }

    it("should execute a profitable arbitrage", async function () {
      // Simulate a profitable scenario - need fresh router rates
      const borrowAmount = ethers.utils.parseEther("1");
      
      // Setup mock rates for this specific test
      await uniRouter.setExchangeRate(ethers.utils.parseUnits("1100", 6), ethers.utils.parseEther("1"));
      await sushiRouter.setExchangeRate(ethers.utils.parseEther("1.1"), ethers.utils.parseUnits("1100", 6));

      const block = await ethers.provider.getBlock("latest");
      const deadline = block.timestamp + 3600;

      const args = [
        borrowAmount,
        [weth.address, usdc.address],
        [usdc.address, weth.address],
        ethers.utils.parseUnits("1000", 6),
        ethers.utils.parseEther("1"),
        deadline,
        ethers.utils.parseEther("0.05")
      ];

      await expect(executeArbAsForwarder(owner.address, args))
        .to.emit(gasless, "ArbSuccess");
    });

    it("should revert with insufficient profit", async function () {
      // Simulate an unprofitable scenario
      const borrowAmount = ethers.utils.parseEther("1");
      
      // Setup rates for break-even scenario (no profit)
      await uniRouter.setExchangeRate(ethers.utils.parseUnits("1000", 6), ethers.utils.parseEther("1"));
      await sushiRouter.setExchangeRate(ethers.utils.parseEther("1"), ethers.utils.parseUnits("1000", 6));

      const block = await ethers.provider.getBlock("latest");
      const deadline = block.timestamp + 3600;

      const args = [
        borrowAmount,
        [weth.address, usdc.address],
        [usdc.address, weth.address],
        ethers.utils.parseUnits("900", 6),
        ethers.utils.parseEther("0.9"),
        deadline,
        ethers.utils.parseEther("0.05")
      ];

      await expect(executeArbAsForwarder(owner.address, args))
        .to.be.revertedWithCustomError(gasless, "InsufficientProfit");
    });

    it("should revert when router slippage check fails", async function () {
      // Simulate slippage on Uniswap - output less than minOutOnUni
      // Router's slippage check triggers before contract's UniSlippageFail
      const borrowAmount = ethers.utils.parseEther("1");
      
      // Setup rates that produce less than minOutOnUni
      await uniRouter.setExchangeRate(ethers.utils.parseUnits("999", 6), ethers.utils.parseEther("1"));
      await sushiRouter.setExchangeRate(ethers.utils.parseEther("1"), ethers.utils.parseUnits("999", 6));

      const block = await ethers.provider.getBlock("latest");
      const deadline = block.timestamp + 3600;

      const args = [
        borrowAmount,
        [weth.address, usdc.address],
        [usdc.address, weth.address],
        ethers.utils.parseUnits("1000", 6), // minOut > actual output
        ethers.utils.parseEther("1"),
        deadline,
        ethers.utils.parseEther("0.05")
      ];

      await expect(executeArbAsForwarder(owner.address, args))
        .to.be.revertedWith("Slippage");
    });

    it("should revert if not called by owner (via forwarder)", async function () {
      const block = await ethers.provider.getBlock("latest");
      await expect(
        gasless
          .connect(other) // Not owner or forwarder
          .executeArb(
            ethers.utils.parseEther("1"),
            [weth.address, usdc.address],
            [usdc.address, weth.address],
            ethers.utils.parseUnits("1000", 6),
            ethers.utils.parseEther("1"),
            block.timestamp + 3600,
            ethers.utils.parseEther("0.05")
          )
      ).to.be.revertedWithCustomError(gasless, "UntrustedForwarder");
    });
  });
});
