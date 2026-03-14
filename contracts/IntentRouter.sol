// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "./AgentRegistry.sol";

/**
 * @title IntentRouter
 * @dev 意图路由协议 - 自动拆解任务并路由给最合适的 agent 组合
 */
contract IntentRouter is AccessControl {
    using SafeERC20 for IERC20;

    bytes32 public constant ROUTER_ROLE = keccak256("ROUTER_ROLE");
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");

    AgentRegistry public registry;

    // 意图
    struct Intent {
        bytes32 id;
        address user;
        string description;      // 高层意图描述
        uint256 budget;          // 总预算
        address paymentToken;
        IntentStatus status;
        uint256 createdAt;
        uint256 completedAt;
    }

    // 子任务
    struct SubTask {
        bytes32 id;
        bytes32 intentId;
        uint256 index;
        string category;
        string description;
        address assignedAgent;
        uint256 price;
        SubTaskStatus status;
        bytes result;
        uint256 startedAt;
        uint256 completedAt;
    }

    // 路由计划
    struct RoutingPlan {
        bytes32 intentId;
        bytes32[] subTaskIds;
        uint256 totalPrice;
        bool approved;
    }

    enum IntentStatus {
        NONE,
        PENDING,
        ROUTED,
        EXECUTING,
        COMPLETED,
        FAILED,
        CANCELLED
    }

    enum SubTaskStatus {
        NONE,
        PENDING,
        ASSIGNED,
        EXECUTING,
        COMPLETED,
        FAILED
    }

    // 状态变量
    mapping(bytes32 => Intent) public intents;
    mapping(bytes32 => SubTask) public subTasks;
    mapping(bytes32 => RoutingPlan) public plans;
    mapping(address => bytes32[]) public userIntents;

    uint256 public intentCounter;
    uint256 public subTaskCounter;

    uint256 public platformFee = 250;  // 2.5%

    // 事件
    event IntentCreated(bytes32 indexed intentId, address user, string description);
    event IntentRouted(bytes32 indexed intentId, bytes32[] subTaskIds);
    event SubTaskAssigned(bytes32 indexed subTaskId, address agent);
    event SubTaskCompleted(bytes32 indexed subTaskId, bytes result);
    event IntentCompleted(bytes32 indexed intentId, uint256 totalCost);
    event PaymentReleased(bytes32 indexed subTaskId, address agent, uint256 amount);

    constructor(address _registry, address admin) {
        registry = AgentRegistry(_registry);
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ADMIN_ROLE, admin);
        _grantRole(ROUTER_ROLE, admin);
    }

    /**
     * @dev 创建意图
     */
    function createIntent(
        string calldata _description,
        uint256 _budget,
        address _paymentToken
    ) external returns (bytes32) {
        intentCounter++;
        bytes32 intentId = keccak256(abi.encodePacked(intentCounter, msg.sender, block.timestamp));

        // 转移预算
        IERC20(_paymentToken).safeTransferFrom(msg.sender, address(this), _budget);

        intents[intentId] = Intent({
            id: intentId,
            user: msg.sender,
            description: _description,
            budget: _budget,
            paymentToken: _paymentToken,
            status: IntentStatus.PENDING,
            createdAt: block.timestamp,
            completedAt: 0
        });

        userIntents[msg.sender].push(intentId);

        emit IntentCreated(intentId, msg.sender, _description);

        return intentId;
    }

    /**
     * @dev 路由意图 (LLM 解析后调用)
     */
    function routeIntent(
        bytes32 _intentId,
        string[] calldata _categories,
        string[] calldata _descriptions,
        address[] calldata _agents,
        uint256[] calldata _prices
    ) external onlyRole(ROUTER_ROLE) returns (bytes32[] memory) {
        require(_categories.length == _descriptions.length, "Length mismatch");
        require(_categories.length == _agents.length, "Length mismatch");
        require(_categories.length == _prices.length, "Length mismatch");

        Intent storage intent = intents[_intentId];
        require(intent.status == IntentStatus.PENDING, "Invalid status");

        bytes32[] memory subTaskIds = new bytes32[](_categories.length);
        uint256 totalCost = 0;

        for (uint256 i = 0; i < _categories.length; i++) {
            subTaskCounter++;
            bytes32 subTaskId = keccak256(abi.encodePacked(subTaskCounter, _intentId, i));

            subTasks[subTaskId] = SubTask({
                id: subTaskId,
                intentId: _intentId,
                index: i,
                category: _categories[i],
                description: _descriptions[i],
                assignedAgent: _agents[i],
                price: _prices[i],
                status: SubTaskStatus.ASSIGNED,
                result: "",
                startedAt: block.timestamp,
                completedAt: 0
            });

            subTaskIds[i] = subTaskId;
            totalCost += _prices[i];

            emit SubTaskAssigned(subTaskId, _agents[i]);
        }

        // 验证预算
        require(totalCost <= intent.budget, "Exceeds budget");

        // 创建路由计划
        plans[_intentId] = RoutingPlan({
            intentId: _intentId,
            subTaskIds: subTaskIds,
            totalPrice: totalCost,
            approved: true
        });

        intent.status = IntentStatus.ROUTED;

        emit IntentRouted(_intentId, subTaskIds);

        return subTaskIds;
    }

    /**
     * @dev 执行子任务
     */
    function executeSubTask(bytes32 _subTaskId) external {
        SubTask storage task = subTasks[_subTaskId];
        require(task.status == SubTaskStatus.ASSIGNED, "Invalid status");
        require(task.assignedAgent == msg.sender, "Not assigned to you");

        task.status = SubTaskStatus.EXECUTING;

        // 实际执行由 agent 链下完成
    }

    /**
     * @dev 完成子任务
     */
    function completeSubTask(
        bytes32 _subTaskId,
        bytes calldata _result
    ) external {
        SubTask storage task = subTasks[_subTaskId];
        require(task.status == SubTaskStatus.EXECUTING, "Invalid status");
        require(task.assignedAgent == msg.sender, "Not assigned to you");

        task.status = SubTaskStatus.COMPLETED;
        task.result = _result;
        task.completedAt = block.timestamp;

        // 释放支付
        _releasePayment(_subTaskId);

        emit SubTaskCompleted(_subTaskId, _result);

        // 检查是否所有子任务完成
        _checkIntentCompletion(task.intentId);
    }

    /**
     * @dev 释放支付
     */
    function _releasePayment(bytes32 _subTaskId) internal {
        SubTask storage task = subTasks[_subTaskId];
        Intent storage intent = intents[task.intentId];

        uint256 platformFeeAmount = (task.price * platformFee) / 10000;
        uint256 agentPayment = task.price - platformFeeAmount;

        IERC20(intent.paymentToken).safeTransfer(task.assignedAgent, agentPayment);

        // 记录完成
        registry.recordCompletion(task.assignedAgent, agentPayment, true);

        emit PaymentReleased(_subTaskId, task.assignedAgent, agentPayment);
    }

    /**
     * @dev 检查意图是否完成
     */
    function _checkIntentCompletion(bytes32 _intentId) internal {
        RoutingPlan storage plan = plans[_intentId];
        Intent storage intent = intents[_intentId];

        bool allCompleted = true;
        for (uint256 i = 0; i < plan.subTaskIds.length; i++) {
            if (subTasks[plan.subTaskIds[i]].status != SubTaskStatus.COMPLETED) {
                allCompleted = false;
                break;
            }
        }

        if (allCompleted) {
            intent.status = IntentStatus.COMPLETED;
            intent.completedAt = block.timestamp;

            // 退还剩余预算
            uint256 remaining = intent.budget - plan.totalPrice;
            if (remaining > 0) {
                IERC20(intent.paymentToken).safeTransfer(intent.user, remaining);
            }

            emit IntentCompleted(_intentId, plan.totalPrice);
        }
    }

    /**
     * @dev 取消意图
     */
    function cancelIntent(bytes32 _intentId) external {
        Intent storage intent = intents[_intentId];
        require(intent.user == msg.sender, "Not your intent");
        require(intent.status == IntentStatus.PENDING || 
                intent.status == IntentStatus.ROUTED, "Cannot cancel");

        // 退款
        uint256 refund = intent.budget;
        RoutingPlan storage plan = plans[_intentId];
        
        // 扣除已完成任务
        for (uint256 i = 0; i < plan.subTaskIds.length; i++) {
            if (subTasks[plan.subTaskIds[i]].status == SubTaskStatus.COMPLETED) {
                refund -= subTasks[plan.subTaskIds[i]].price;
            }
        }

        if (refund > 0) {
            IERC20(intent.paymentToken).safeTransfer(intent.user, refund);
        }

        intent.status = IntentStatus.CANCELLED;
    }

    /**
     * @dev 获取意图信息
     */
    function getIntent(bytes32 _intentId) external view returns (Intent memory) {
        return intents[_intentId];
    }

    /**
     * @dev 获取子任务信息
     */
    function getSubTask(bytes32 _subTaskId) external view returns (SubTask memory) {
        return subTasks[_subTaskId];
    }

    /**
     * @dev 获取路由计划
     */
    function getRoutingPlan(bytes32 _intentId) external view returns (RoutingPlan memory) {
        return plans[_intentId];
    }

    /**
     * @dev 获取用户意图列表
     */
    function getUserIntents(address _user) external view returns (bytes32[] memory) {
        return userIntents[_user];
    }

    // 管理函数
    function setPlatformFee(uint256 _fee) external onlyRole(ADMIN_ROLE) {
        require(_fee <= 1000, "Fee too high");  // max 10%
        platformFee = _fee;
    }
}
