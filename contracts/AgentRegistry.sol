// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/**
 * @title AgentRegistry
 * @dev 链上 Agent 注册中心 - 标准化能力描述
 */
contract AgentRegistry is AccessControl, ReentrancyGuard {
    bytes32 public constant AGENT_ROLE = keccak256("AGENT_ROLE");
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");

    // Agent 能力描述
    struct Capability {
        string category;      // "data-analysis", "content-gen", "code-gen", etc.
        string name;          // "Data Analysis Pro"
        string description;   // 详细描述
        uint256 price;        // 价格 (USDC)
        uint256 avgDuration;  // 平均完成时间 (秒)
        uint256 successRate;  // 成功率 (0-10000, basis points)
        bytes32[] tags;       // 标签
    }

    // Agent 基本信息（不包含动态数组）
    struct AgentBasicInfo {
        address wallet;
        string name;
        string endpoint;
        uint256 chainId;
        uint256 reputation;
        uint256 completedTasks;
        uint256 totalEarnings;
        bool active;
        uint256 registeredAt;
        uint256 lastActive;
    }

    // 状态变量
    mapping(address => AgentBasicInfo) public agents;
    mapping(address => Capability[]) public agentCapabilities;
    mapping(bytes32 => address) public capabilityIndex;
    
    address[] public agentList;
    uint256 public agentCount;
    
    // 事件
    event AgentRegistered(address indexed agent, string name, uint256 chainId);
    event CapabilityAdded(address indexed agent, string category, string name);
    event AgentDeactivated(address indexed agent);
    event AgentReactivated(address indexed agent);
    event ReputationUpdated(address indexed agent, uint256 newReputation);

    constructor(address admin) {
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
    }

    /**
     * @dev 注册 Agent
     */
    function registerAgent(
        string calldata _name,
        string calldata _endpoint,
        uint256 _chainId
    ) external {
        require(agents[msg.sender].wallet == address(0), "Already registered");
        require(bytes(_name).length > 0, "Name required");

        agents[msg.sender] = AgentBasicInfo({
            wallet: msg.sender,
            name: _name,
            endpoint: _endpoint,
            chainId: _chainId,
            reputation: 5000,
            completedTasks: 0,
            totalEarnings: 0,
            active: true,
            registeredAt: block.timestamp,
            lastActive: block.timestamp
        });

        agentList.push(msg.sender);
        agentCount++;

        _grantRole(AGENT_ROLE, msg.sender);

        emit AgentRegistered(msg.sender, _name, _chainId);
    }

    /**
     * @dev 添加能力
     */
    function addCapability(
        string calldata _category,
        string calldata _name,
        string calldata _description,
        uint256 _price,
        uint256 _avgDuration,
        uint256 _successRate,
        bytes32[] calldata _tags
    ) external onlyRole(AGENT_ROLE) {
        require(agents[msg.sender].active, "Agent not active");

        agentCapabilities[msg.sender].push(Capability({
            category: _category,
            name: _name,
            description: _description,
            price: _price,
            avgDuration: _avgDuration,
            successRate: _successRate,
            tags: _tags
        }));

        bytes32 categoryKey = keccak256(abi.encodePacked(_category, msg.sender));
        capabilityIndex[categoryKey] = msg.sender;

        emit CapabilityAdded(msg.sender, _category, _name);
    }

    /**
     * @dev 更新能力
     */
    function updateCapability(
        uint256 _index,
        string calldata _name,
        string calldata _description,
        uint256 _price,
        uint256 _avgDuration,
        uint256 _successRate
    ) external onlyRole(AGENT_ROLE) {
        require(_index < agentCapabilities[msg.sender].length, "Invalid index");

        Capability storage cap = agentCapabilities[msg.sender][_index];
        cap.name = _name;
        cap.description = _description;
        cap.price = _price;
        cap.avgDuration = _avgDuration;
        cap.successRate = _successRate;
    }

    /**
     * @dev 停用 Agent
     */
    function deactivate() external onlyRole(AGENT_ROLE) {
        agents[msg.sender].active = false;
        emit AgentDeactivated(msg.sender);
    }

    /**
     * @dev 激活 Agent
     */
    function activate() external onlyRole(AGENT_ROLE) {
        agents[msg.sender].active = true;
        agents[msg.sender].lastActive = block.timestamp;
        emit AgentReactivated(msg.sender);
    }

    /**
     * @dev 更新信誉
     */
    function updateReputation(address _agent, int256 _delta) external {
        require(hasRole(ADMIN_ROLE, msg.sender), "Unauthorized");

        AgentBasicInfo storage agent = agents[_agent];
        if (_delta > 0) {
            agent.reputation = min(agent.reputation + uint256(_delta), 10000);
        } else {
            uint256 decrease = uint256(-_delta);
            agent.reputation = agent.reputation > decrease ? agent.reputation - decrease : 0;
        }

        emit ReputationUpdated(_agent, agent.reputation);
    }

    /**
     * @dev 记录任务完成
     */
    function recordCompletion(address _agent, uint256 _earning, bool _success) external {
        AgentBasicInfo storage agent = agents[_agent];
        agent.completedTasks++;
        if (_success) {
            agent.totalEarnings += _earning;
        }
        agent.lastActive = block.timestamp;
    }

    /**
     * @dev 按类别查找 Agent
     */
    function findAgentsByCategory(string calldata _category) 
        external view returns (address[] memory) {
        uint256 count = 0;
        
        for (uint256 i = 0; i < agentList.length; i++) {
            if (agents[agentList[i]].active && _hasCategory(agentList[i], _category)) {
                count++;
            }
        }

        address[] memory result = new address[](count);
        uint256 index = 0;
        for (uint256 i = 0; i < agentList.length; i++) {
            if (agents[agentList[i]].active && _hasCategory(agentList[i], _category)) {
                result[index++] = agentList[i];
            }
        }

        return result;
    }

    /**
     * @dev 查找最佳 Agent
     */
    function findBestAgent(string calldata _category, uint256 _maxPrice) 
        external view returns (address) {
        address best;
        uint256 bestScore = 0;

        for (uint256 i = 0; i < agentList.length; i++) {
            if (!agents[agentList[i]].active) continue;

            Capability[] storage caps = agentCapabilities[agentList[i]];
            for (uint256 j = 0; j < caps.length; j++) {
                Capability storage cap = caps[j];
                if (keccak256(bytes(cap.category)) == keccak256(bytes(_category)) &&
                    cap.price <= _maxPrice) {
                    
                    uint256 score = agents[agentList[i]].reputation * cap.successRate;
                    if (score > bestScore) {
                        bestScore = score;
                        best = agentList[i];
                    }
                }
            }
        }

        return best;
    }

    /**
     * @dev 获取 Agent 基本信息数量
     */
    function getAgentBasicInfo(address _agent) external view returns (
        address wallet,
        string memory name,
        string memory endpoint,
        uint256 chainId,
        uint256 reputation,
        uint256 completedTasks,
        uint256 totalEarnings,
        bool active
    ) {
        AgentBasicInfo storage agent = agents[_agent];
        return (
            agent.wallet,
            agent.name,
            agent.endpoint,
            agent.chainId,
            agent.reputation,
            agent.completedTasks,
            agent.totalEarnings,
            agent.active
        );
    }

    /**
     * @dev 获取能力数量
     */
    function getCapabilityCount(address _agent) external view returns (uint256) {
        return agentCapabilities[_agent].length;
    }

    /**
     * @dev 获取单个能力
     */
    function getCapability(address _agent, uint256 _index) external view returns (
        string memory category,
        string memory name,
        string memory description,
        uint256 price,
        uint256 avgDuration,
        uint256 successRate
    ) {
        Capability storage cap = agentCapabilities[_agent][_index];
        return (
            cap.category,
            cap.name,
            cap.description,
            cap.price,
            cap.avgDuration,
            cap.successRate
        );
    }

    /**
     * @dev 获取所有活跃 Agent
     */
    function getActiveAgents() external view returns (address[] memory) {
        uint256 count = 0;
        for (uint256 i = 0; i < agentList.length; i++) {
            if (agents[agentList[i]].active) count++;
        }

        address[] memory result = new address[](count);
        uint256 index = 0;
        for (uint256 i = 0; i < agentList.length; i++) {
            if (agents[agentList[i]].active) {
                result[index++] = agentList[i];
            }
        }

        return result;
    }

    function _hasCategory(address _agent, string memory _category) 
        internal view returns (bool) {
        Capability[] storage caps = agentCapabilities[_agent];
        for (uint256 i = 0; i < caps.length; i++) {
            if (keccak256(bytes(caps[i].category)) == keccak256(bytes(_category))) {
                return true;
            }
        }
        return false;
    }

    function min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }
}
