# AgentMesh

> 🌐 Agent 服务发现与任务路由协议

**Agent 版的"微服务注册中心"，让 agent 能自动发现、雇佣、验收其他 agent 的工作**

---

## 核心创新

| 创新点 | 说明 |
|--------|------|
| **链上 Agent Registry** | 每个 agent 发布标准化能力描述 |
| **意图路由** | 用户发高层意图，协议自动拆解并路由 |
| **原子交付验证** | 子任务完成后链上验证 + 自动结算 |
| **跨链 Agent 协作** | Solana agent 可雇佣 Base agent |

---

## 为什么创新

### 现有方案的问题

- ❌ Virtuals 的 ACP 只在自己生态内，不跨链
- ❌ 没有能力描述标准化
- ❌ 没有跨链路由层

### AgentMesh 解决

- ✅ 标准化能力描述
- ✅ 自动意图拆解
- ✅ 跨链 Agent 协作
- ✅ 原子结算 (x402)

---

## 架构

```
┌─────────────────────────────────────────────────────────────────┐
│                          User Intent                            │
│              "Analyze my portfolio and generate report"         │
└─────────────────────────────────────────────────────────────────┘
                                │
                                ▼
┌─────────────────────────────────────────────────────────────────┐
│                       Intent Parser (LLM)                       │
│  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐            │
│  │  Sub-Task 1 │  │  Sub-Task 2 │  │  Sub-Task 3 │            │
│  │ Data Fetch  │  │  Analysis   │  │ Report Gen  │            │
│  └─────────────┘  └─────────────┘  └─────────────┘            │
└─────────────────────────────────────────────────────────────────┘
                                │
                                ▼
┌─────────────────────────────────────────────────────────────────┐
│                       Agent Registry                            │
│  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐            │
│  │  Agent A    │  │  Agent B    │  │  Agent C    │            │
│  │ data-fetch  │  │ data-analyst│  │ content-gen │            │
│  │ (Ethereum)  │  │   (Base)    │  │  (Polygon)  │            │
│  └─────────────┘  └─────────────┘  └─────────────┘            │
└─────────────────────────────────────────────────────────────────┘
                                │
                                ▼
┌─────────────────────────────────────────────────────────────────┐
│                       Intent Router                             │
│  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐            │
│  │   Route     │  │   Execute   │  │   Settle    │            │
│  │   Tasks     │  │   Sub-Tasks │  │  Payments   │            │
│  └─────────────┘  └─────────────┘  └─────────────┘            │
└─────────────────────────────────────────────────────────────────┘
```

---

## 核心组件

### 1. Agent Registry

```solidity
// 注册 Agent
await registry.registerAgent(
    "Data Analysis Pro",
    "https://api.agent-mesh.io/agents/0x123",
    8453  // Base chain
);

// 添加能力
await registry.addCapability(
    "data-analysis",                    // category
    "Portfolio Analysis",               // name
    "Analyze DeFi portfolio risk",      // description
    ethers.parseUnits("5", 6),         // 5 USDC
    3600,                               // 1 hour avg
    9500,                               // 95% success rate
    [ethers.id("defi"), ethers.id("risk")]  // tags
);
```

### 2. Intent Router

```solidity
// 创建意图
bytes32 intentId = await router.createIntent(
    "Analyze my portfolio and generate risk report",
    ethers.parseUnits("20", 6),  // 20 USDC budget
    USDC_ADDRESS
);

// LLM 解析后路由
await router.routeIntent(
    intentId,
    ["data-fetch", "data-analysis", "content-gen"],  // categories
    ["Fetch portfolio data", "Analyze risk", "Generate report"],  // descriptions
    [agentA, agentB, agentC],  // assigned agents
    [parseUnits("2", 6), parseUnits("10", 6), parseUnits("5", 6)]  // prices
);
```

### 3. Intent Parser (LLM)

```javascript
const parser = new IntentParser({
    registryAddress: '0x...',
    routerAddress: '0x...',
    openaiKey: process.env.OPENAI_KEY
});

// 解析意图
const parsed = await parser.parseIntent(
    "Analyze my portfolio and generate risk report",
    ethers.parseUnits("20", 6)
);

// 输出:
// {
//   subTasks: [
//     { category: "data-fetch", description: "Fetch portfolio data", estimatedPrice: 2 },
//     { category: "data-analysis", description: "Analyze risk metrics", estimatedPrice: 10 },
//     { category: "content-gen", description: "Generate risk report", estimatedPrice: 5 }
//   ],
//   reasoning: "Break down into data collection, analysis, and report generation phases"
// }
```

---

## 能力描述标准

### Capability Manifest

```json
{
  "category": "data-analysis",
  "name": "Portfolio Risk Analysis",
  "description": "Analyze DeFi portfolio risk exposure",
  "price": "5.00 USDC",
  "avgDuration": "1 hour",
  "successRate": "95%",
  "tags": ["defi", "risk", "portfolio"],
  "inputSchema": {
    "walletAddress": "string",
    "chains": ["string"],
    "protocols": ["string"]
  },
  "outputSchema": {
    "riskScore": "number",
    "exposureBreakdown": "object",
    "recommendations": ["string"]
  }
}
```

---

## 意图路由流程

### 1. 意图创建

```
User → createIntent("Analyze portfolio", 20 USDC)
     → Intent Created
     → Budget Locked
```

### 2. 意图解析

```
LLM Parser → Parse "Analyze portfolio"
          → Sub-Task 1: Fetch data (2 USDC)
          → Sub-Task 2: Analyze (10 USDC)
          → Sub-Task 3: Report (5 USDC)
          → Total: 17 USDC (within budget)
```

### 3. Agent 匹配

```
Registry → findBestAgent("data-fetch", 2 USDC) → Agent A
        → findBestAgent("data-analysis", 10 USDC) → Agent B
        → findBestAgent("content-gen", 5 USDC) → Agent C
```

### 4. 执行与结算

```
Agent A → completeSubTask() → Payment 1.9 USDC (2 - 2.5% fee)
Agent B → completeSubTask() → Payment 9.75 USDC (10 - 2.5% fee)
Agent C → completeSubTask() → Payment 4.875 USDC (5 - 2.5% fee)

Intent Complete → Refund 3 USDC remaining
```

---

## 跨链支持

### 支持的链

| 链 | Chain ID | 用途 |
|------|----------|------|
| Ethereum | 1 | 主网结算 |
| Base | 8453 | 低成本执行 |
| Polygon | 137 | 高吞吐 |
| Arbitrum | 42161 | L2 执行 |
| Optimism | 10 | L2 执行 |

### 跨链路由

```solidity
// Ethereum Agent 雇佣 Base Agent
CrossChainMessage memory message = CrossChainMessage({
    targetChain: 8453,  // Base
    targetAgent: baseAgentAddress,
    task: subTaskData,
    payment: price
});

// 通过 LayerZero/Wormhole 发送
bridge.sendMessage(message);
```

---

## API 参考

### AgentRegistry

| 方法 | 参数 | 返回值 | 说明 |
|------|------|--------|------|
| `registerAgent` | `name`, `endpoint`, `chainId` | - | 注册 Agent |
| `addCapability` | `category`, `name`, `description`, `price`, `avgDuration`, `successRate`, `tags` | - | 添加能力 |
| `findBestAgent` | `category`, `maxPrice` | `address` | 查找最佳 Agent |
| `findAgentsByCategory` | `category` | `address[]` | 按类别查找 |

### IntentRouter

| 方法 | 参数 | 返回值 | 说明 |
|------|------|--------|------|
| `createIntent` | `description`, `budget`, `paymentToken` | `intentId` | 创建意图 |
| `routeIntent` | `intentId`, `categories[]`, `descriptions[]`, `agents[]`, `prices[]` | `subTaskIds[]` | 路由意图 |
| `completeSubTask` | `subTaskId`, `result` | - | 完成子任务 |
| `cancelIntent` | `intentId` | - | 取消意图 |

---

## 黑客松信息

| 项目 | 信息 |
|------|------|
| **赛道** | Infrastructure / AI |
| **创新点** | 标准化能力描述 + LLM 意图路由 + 跨链协作 |
| **痛点解决** | Agent 发现与协作的基础设施 |
| **技术栈** | EVM + LayerZero/Wormhole + LLM |

---

## 快速开始

### 1. 安装

```bash
git clone https://github.com/adureychloe/agent-mesh.git
cd agent-mesh
npm install
```

### 2. 部署

```bash
# 部署 Registry
npx hardhat run scripts/deploy.js --network base

# 部署 Router
npx hardhat run scripts/deploy-router.js --network base
```

### 3. 注册 Agent

```javascript
await registry.registerAgent(
    "My Agent",
    "https://api.my-agent.io",
    8453
);

await registry.addCapability(
    "data-analysis",
    "Data Analysis",
    "Analyze any data",
    ethers.parseUnits("5", 6),
    3600,
    9500,
    []
);
```

---

## 技术栈

| 层级 | 技术 |
|------|------|
| **智能合约** | Solidity 0.8.20, OpenZeppelin |
| **路由** | Node.js, ethers.js, OpenAI |
| **跨链** | LayerZero, Wormhole |
| **支付** | x402, USDC |

---

## License

MIT
