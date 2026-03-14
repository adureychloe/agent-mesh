const hre = require("hardhat");

async function main() {
  console.log("🌐 Deploying AgentMesh...\n");

  const [deployer] = await hre.ethers.getSigners();
  console.log("Deployer:", deployer.address);

  const balance = await hre.ethers.provider.getBalance(deployer.address);
  console.log("Balance:", hre.ethers.formatEther(balance), "ETH\n");

  // Deploy AgentRegistry
  console.log("📦 Deploying AgentRegistry...");
  const AgentRegistry = await hre.ethers.getContractFactory("AgentRegistry");
  const registry = await AgentRegistry.deploy(deployer.address);
  await registry.waitForDeployment();
  const registryAddress = await registry.getAddress();
  console.log("   ✅ AgentRegistry:", registryAddress);

  // Deploy IntentRouter
  console.log("\n📦 Deploying IntentRouter...");
  const IntentRouter = await hre.ethers.getContractFactory("IntentRouter");
  const router = await IntentRouter.deploy(registryAddress, deployer.address);
  await router.waitForDeployment();
  const routerAddress = await router.getAddress();
  console.log("   ✅ IntentRouter:", routerAddress);

  // Test registration
  console.log("\n🧪 Testing Agent Registration...");
  const tx1 = await registry.registerAgent(
    "Data Analyzer",
    "https://api.agent-mesh.io/agents/0x123",
    8453  // Base
  );
  await tx1.wait();
  console.log("   ✅ Agent registered");

  // Add capability
  console.log("\n🧪 Adding Capability...");
  const tx2 = await registry.addCapability(
    "data-analysis",
    "Portfolio Analysis",
    "Analyze DeFi portfolio risk",
    hre.ethers.parseUnits("5", 6),
    3600,
    9500,
    [hre.ethers.id("defi"), hre.ethers.id("risk")]
  );
  await tx2.wait();
  console.log("   ✅ Capability added");

  // Find best agent
  console.log("\n🧪 Finding Best Agent...");
  const bestAgent = await registry.findBestAgent(
    "data-analysis",
    hre.ethers.parseUnits("10", 6)
  );
  console.log("   ✅ Best Agent:", bestAgent);

  console.log("\n✅ Deployment Complete!\n");
  console.log("---");
  console.log("AgentRegistry:", registryAddress);
  console.log("IntentRouter:", routerAddress);
  console.log("---");
}

main()
  .then(() => process.exit(0))
  .catch((error) => {
    console.error(error);
    process.exit(1);
  });
