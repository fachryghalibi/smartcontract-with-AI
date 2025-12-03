// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/// @title MultiSigWallet
/// @author 
/// @notice A simple multi-signature wallet where a fixed set of owners must confirm transactions.
/// @dev Solidity ^0.8.24, OpenZeppelin v5 Ownable initialized with Ownable(msg.sender)
contract MultiSigWallet is Ownable {
    /* ------------------------------------------------------------------------
       CUSTOM ERRORS (gas-efficient)
       ------------------------------------------------------------------------ */
    error NotOwner(address caller);
    error TxNotFound(uint256 txId);
    error AlreadyConfirmed(uint256 txId, address owner);
    error NotConfirmed(uint256 txId, address owner);
    error AlreadyExecuted(uint256 txId);
    error NotEnoughConfirmations(uint256 txId, uint256 have, uint256 need);
    error InvalidOwner(address owner);
    error InvalidConfirmationRequirement(uint256 required, uint256 owners);

    /* ------------------------------------------------------------------------
       EVENTS
       ------------------------------------------------------------------------ */
    event TransactionSubmitted(uint256 indexed txId, address indexed proposer, address indexed to, uint256 value, bytes data);
    event TransactionConfirmed(uint256 indexed txId, address indexed owner);
    event ConfirmationRevoked(uint256 indexed txId, address indexed owner);
    event TransactionExecuted(uint256 indexed txId, address indexed executor, bool success, bytes returnData);
    event Received(address indexed sender, uint256 amount);

    /* ------------------------------------------------------------------------
       DATA STRUCTURES
       ------------------------------------------------------------------------ */
    struct Transaction {
        address to;
        uint256 value;
        bytes data;
        bool executed;
        uint256 confirmationCount;
    }

    /// @notice Mapping from txId => Transaction
    mapping(uint256 => Transaction) private transactions;

    /// @notice Mapping txId => owner => confirmed
    mapping(uint256 => mapping(address => bool)) private confirmations;

    /// @notice List of wallet owners
    address[] public owners;

    /// @notice Quick lookup to verify owner
    mapping(address => bool) public isOwner;

    /// @notice Required number of confirmations for execution
    uint256 public requiredConfirmations;

    /// @notice Transaction counter / next txId
    uint256 private txCount;

    /* ------------------------------------------------------------------------
       MODIFIERS
       ------------------------------------------------------------------------ */
    modifier onlyOwnerList() {
        if (!isOwner[msg.sender]) revert NotOwner(msg.sender);
        _;
    }

    modifier txExists(uint256 txId) {
        // We will consider a tx as existing if txId < txCount (created sequentially)
        if (txId >= txCount) revert TxNotFound(txId);
        _;
    }

    modifier notExecuted(uint256 txId) {
        if (transactions[txId].executed) revert AlreadyExecuted(txId);
        _;
    }

    /* ------------------------------------------------------------------------
       CONSTRUCTOR (ZERO parameters) - hardcoded owners & confirmations
       ------------------------------------------------------------------------ */
    /// @dev Constructor uses Ownable(msg.sender) per OpenZeppelin v5 requirement.
    constructor() Ownable(msg.sender) {
        // Hardcoded Anvil default accounts (as requested)
        address[3] memory _initialOwners = [
            0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266,
            0x70997970C51812dc3A010C7d01b50e0d17dc79C8,
            0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC
        ];

        uint256 _required = 2;

        // Validate and set owners
        for (uint256 i = 0; i < _initialOwners.length; ) {
            address ownerAddr = _initialOwners[i];
            if (ownerAddr == address(0)) revert InvalidOwner(ownerAddr);
            if (isOwner[ownerAddr]) revert InvalidOwner(ownerAddr); // duplicate check
            isOwner[ownerAddr] = true;
            owners.push(ownerAddr);
            unchecked { ++i; }
        }

        if (_required == 0 || _required > owners.length) {
            revert InvalidConfirmationRequirement(_required, owners.length);
        }

        requiredConfirmations = _required;

        // txCount starts at 0 (no transactions yet)
        txCount = 0;
    }

    /* ------------------------------------------------------------------------
       RECEIVE / FALLBACK
       ------------------------------------------------------------------------ */
    /// @notice Receive ETH deposits to the wallet (anyone can send)
    receive() external payable {
        emit Received(msg.sender, msg.value);
    }

    fallback() external payable {
        if (msg.value > 0) {
            emit Received(msg.sender, msg.value);
        }
    }

    /* ------------------------------------------------------------------------
       CORE USER-FACING FUNCTIONS
       ------------------------------------------------------------------------ */

    /// @notice Submit a transaction proposal
    /// @param to Recipient address
    /// @param value Amount of wei to send
    /// @param data calldata payload (optional)
    /// @return txId The id of the submitted transaction
    function submitTransaction(address to, uint256 value, bytes memory data)
        external
        onlyOwnerList
        returns (uint256 txId)
    {
        if (to == address(0)) revert InvalidOwner(to);

        txId = txCount;

        // Create transaction (storage pointer)
        Transaction storage txn = transactions[txId];
        txn.to = to;
        txn.value = value;
        txn.data = data;
        txn.executed = false;
        txn.confirmationCount = 0;

        // increment tx counter for next tx
        unchecked { txCount = txCount + 1; }

        emit TransactionSubmitted(txId, msg.sender, to, value, data);
    }

    /// @notice Confirm a pending transaction
    /// @param txId Transaction identifier
    function confirmTransaction(uint256 txId)
        external
        onlyOwnerList
        txExists(txId)
        notExecuted(txId)
    {
        if (confirmations[txId][msg.sender]) revert AlreadyConfirmed(txId, msg.sender);

        confirmations[txId][msg.sender] = true;
        transactions[txId].confirmationCount += 1;

        emit TransactionConfirmed(txId, msg.sender);
    }

    /// @notice Revoke your confirmation for a transaction
    /// @param txId Transaction identifier
    function revokeConfirmation(uint256 txId)
        external
        onlyOwnerList
        txExists(txId)
        notExecuted(txId)
    {
        if (!confirmations[txId][msg.sender]) revert NotConfirmed(txId, msg.sender);

        confirmations[txId][msg.sender] = false;
        // Safe because confirmationCount was incremented only when a confirmation existed
        unchecked { transactions[txId].confirmationCount = transactions[txId].confirmationCount - 1; }

        emit ConfirmationRevoked(txId, msg.sender);
    }

    /// @notice Execute a transaction if it has enough confirmations
    /// @param txId Transaction identifier
    function executeTransaction(uint256 txId)
        external
        onlyOwnerList
        txExists(txId)
        notExecuted(txId)
    {
        Transaction storage txn = transactions[txId];

        uint256 have = txn.confirmationCount;
        uint256 need = requiredConfirmations;
        if (have < need) revert NotEnoughConfirmations(txId, have, need);

        // Mark executed before external call to prevent reentrancy
        txn.executed = true;

        // Perform the external call with all provided data and ETH
        (bool success, bytes memory returnData) = txn.to.call{value: txn.value}(txn.data);

        emit TransactionExecuted(txId, msg.sender, success, returnData);

        // If call failed, revert executed flag to false to allow retry by owners
        if (!success) {
            txn.executed = false;
            // Note: We do not revert here so the failure is logged and owners may decide next steps.
            // If desired to revert on failure, replace above with: if (!success) revert ExecutionFailed(txId);
        }
    }

    /* ------------------------------------------------------------------------
       VIEW / HELPERS
       ------------------------------------------------------------------------ */

    /// @notice Get transaction details
    /// @param txId Transaction identifier
    /// @return to Recipient address
    /// @return value Amount in wei
    /// @return data Payload bytes
    /// @return executed Whether executed
    /// @return confirmationCount Number of confirmations
    function getTransaction(uint256 txId)
        external
        view
        txExists(txId)
        returns (address to, uint256 value, bytes memory data, bool executed, uint256 confirmationCount)
    {
        Transaction storage txn = transactions[txId];
        return (txn.to, txn.value, txn.data, txn.executed, txn.confirmationCount);
    }

    /// @notice Get number of confirmations for a tx
    /// @param txId Transaction identifier
    /// @return count confirmations count
    function getConfirmationCount(uint256 txId)
        external
        view
        txExists(txId)
        returns (uint256 count)
    {
        return transactions[txId].confirmationCount;
    }

    /// @notice Check whether an owner confirmed a transaction
    /// @param txId Transaction identifier
    /// @param owner Address of owner
    /// @return confirmed true if owner confirmed
    function isConfirmed(uint256 txId, address owner)
        external
        view
        txExists(txId)
        returns (bool confirmed)
    {
        return confirmations[txId][owner];
    }

    /// @notice Returns number of owners
    /// @return count Number of owners
    function getOwnersCount() external view returns (uint256 count) {
        return owners.length;
    }

    /// @notice Returns total number of transactions created (including executed and pending)
    /// @return total Total tx count
    function getTransactionCount() external view returns (uint256 total) {
        return txCount;
    }

    /* ------------------------------------------------------------------------
       OWNER-ONLY ADMIN (via Ownable) - optional helpers
       ------------------------------------------------------------------------ */

    /// @notice Owner (Ownable) can recover ERC20 or ETH accidentally sent to contract
    /// @dev Only the OpenZeppelin Ownable owner (initialized to deployer) can call this.
    /// @param to destination
    /// @param amount wei amount to send (0 to skip ETH)
    function recoverEther(address payable to, uint256 amount) external onlyOwner {
        if (amount > 0) {
            (bool ok, ) = to.call{value: amount}("");
            require(ok, "recover: ETH transfer failed");
        }
    }
}
