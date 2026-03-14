const { ethers } = require('ethers');
const OpenAI = require('openai');

/**
 * Intent Parser & Router
 * LLM 意图解析与路由
 */
class IntentParser {
    constructor(config) {
        this.provider = new ethers.JsonRpcProvider(config.rpcUrl);
        this.wallet = new ethers.Wallet(config.privateKey, this.provider);
        this.registry = new ethers.Contract(config.registryAddress, this.getRegistryABI(), this.wallet);
        this.router = new ethers.Contract(config.routerAddress, this.getRouterABI(), this.wallet);
        this.openai = new OpenAI({ apiKey: config.openaiKey });
    }

    /**
     * 解析意图
     */
    async parseIntent(description, budget) {
        const prompt = `
Parse this user intent into sub-tasks:

Intent: "${description}"
Budget: ${ethers.formatUnits(budget, 6)} USDC

Available Agent Categories:
- data-analysis: Data processing and analysis
- content-gen: Content generation (text, images)
- code-gen: Code generation and review
- research: Research and information gathering
- translation: Translation services
- summarization: Text summarization

Return JSON:
{
    "subTasks": [
        {
            "category": "category-name",
            "description": "specific task description",
            "estimatedPrice": price_in_usdc
        }
    ],
    "reasoning": "brief explanation of routing decision"
}

Requirements:
1. Break down complex intents into logical sub-tasks
2. Each sub-task should map to one category
3. Total estimated price should fit within budget
4. Order sub-tasks by dependency (earlier tasks provide input to later ones)
`;

        try {
            const response = await this.openai.chat.completions.create({
                model: "gpt-4",
                messages: [
                    {
                        role: "system",
                        content: "You are an AI task decomposition expert. Break down complex intents into atomic sub-tasks that can be assigned to specialized agents."
                    },
                    {
                        role: "user",
                        content: prompt
                    }
                ],
                temperature: 0.3,
                response_format: { type: "json_object" }
            });

            return JSON.parse(response.choices[0].message.content);
        } catch (error) {
            console.error('Intent parsing failed:', error.message);
            return null;
        }
    }

    /**
     * 路由意图
     */
    async routeIntent(intentId, parsedIntent) {
        const { subTasks } = parsedIntent;

        const categories = [];
        const descriptions = [];
        const agents = [];
        const prices = [];

        for (const task of subTasks) {
            // 找到最佳 Agent
            const bestAgent = await this.findBestAgent(task.category, task.estimatedPrice);
            
            if (!bestAgent || bestAgent === ethers.ZeroAddress) {
                console.log(`No agent found for category: ${task.category}`);
                continue;
            }

            categories.push(task.category);
            descriptions.push(task.description);
            agents.push(bestAgent);
            prices.push(ethers.parseUnits(task.estimatedPrice.toString(), 6));
        }

        if (categories.length === 0) {
            throw new Error('No suitable agents found for any sub-task');
        }

        // 调用路由合约
        const tx = await this.router.routeIntent(
            intentId,
            categories,
            descriptions,
            agents,
            prices
        );

        const receipt = await tx.wait();

        // 解析事件获取 subTaskIds
        const event = receipt.logs.find(log => {
            try {
                const parsed = this.router.interface.parseLog(log);
                return parsed.name === 'IntentRouted';
            } catch {
                return false;
            }
        });

        if (event) {
            const parsed = this.router.interface.parseLog(event);
            return parsed.args.subTaskIds;
        }

        return [];
    }

    /**
     * 查找最佳 Agent
     */
    async findBestAgent(category, maxPrice) {
        const priceWei = ethers.parseUnits(maxPrice.toString(), 6);
        return await this.registry.findBestAgent(category, priceWei);
    }

    /**
     * 获取 Agent 信息
     */
    async getAgentInfo(agentAddress) {
        return await this.registry.getAgent(agentAddress);
    }

    /**
     * 完整流程：解析 + 路由
     */
    async processIntent(intentId, description, budget) {
        console.log(`\n🧠 Processing Intent: ${intentId}`);
        console.log(`   Description: ${description}`);

        // 1. 解析意图
        console.log('\n   Step 1: Parsing intent...');
        const parsed = await this.parseIntent(description, budget);
        
        if (!parsed) {
            throw new Error('Intent parsing failed');
        }

        console.log(`   Found ${parsed.subTasks.length} sub-tasks`);
        console.log(`   Reasoning: ${parsed.reasoning}`);

        // 2. 路由
        console.log('\n   Step 2: Routing to agents...');
        const subTaskIds = await this.routeIntent(intentId, parsed);

        console.log(`   Routed to ${subTaskIds.length} agents`);

        return {
            parsed,
            subTaskIds
        };
    }

    /**
     * 获取 Registry ABI
     */
    getRegistryABI() {
        return [
            "function findBestAgent(string, uint256) view returns (address)",
            "function getAgent(address) view returns (tuple(address,string,string,uint256,tuple[],uint256,uint256,uint256,bool,uint256,uint256))"
        ];
    }

    /**
     * 获取 Router ABI
     */
    getRouterABI() {
        return [
            "function routeIntent(bytes32,string[],string[],address[],uint256[]) returns (bytes32[])",
            "event IntentRouted(bytes32 indexed intentId, bytes32[] subTaskIds)"
        ];
    }
}

module.exports = { IntentParser };
