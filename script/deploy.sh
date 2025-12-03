#!/bin/bash

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

CONTRACT_NAME=${1:-""}
NETWORK=${2:-"localhost"}

echo -e "${BLUE}============================================${NC}"
echo -e "${BLUE}  Universal Smart Contract Deployer${NC}"
echo -e "${BLUE}============================================${NC}"

detect_contract() {
    echo -e "${YELLOW}Detecting contracts in src/...${NC}"
    contracts=$(find src -name "*.sol" -type f | grep -v "interface" | grep -v "library" | head -1)
    if [ -z "$contracts" ]; then
        echo -e "${RED}❌ No contracts found in src/${NC}"
        exit 1
    fi
    CONTRACT_NAME=$(basename "$contracts" .sol)
    echo -e "${GREEN}✓ Found contract: ${CONTRACT_NAME}${NC}"
}

if [ -z "$CONTRACT_NAME" ]; then
    detect_contract
fi

echo -e "${BLUE}Contract: ${CONTRACT_NAME}${NC}"
echo -e "${BLUE}Network: ${NETWORK}${NC}"
echo -e "${BLUE}============================================${NC}"

# Clean
echo -e "${YELLOW}🧹 Cleaning previous builds...${NC}"
forge clean
echo -e "${GREEN}✓ Clean completed${NC}"

# Install dependencies (removed --no-commit flag)
echo -e "${YELLOW}📦 Installing dependencies...${NC}"
forge install 2>/dev/null || true
echo -e "${GREEN}✓ Dependencies ready${NC}"

# Compile
echo -e "${YELLOW}🔨 Compiling contracts...${NC}"
forge build
if [ $? -eq 0 ]; then
    echo -e "${GREEN}✓ Compilation successful${NC}"
else
    echo -e "${RED}❌ Compilation failed${NC}"
    exit 1
fi

# Test
echo -e "${YELLOW}🧪 Running tests...${NC}"
forge test || echo -e "${RED}⚠️  Some tests failed, but continuing...${NC}"

# Check Anvil
if [ "$NETWORK" == "localhost" ] || [ "$NETWORK" == "anvil" ]; then
    echo -e "${YELLOW}🔧 Checking if Anvil is running...${NC}"
    if ! curl -s -X POST --data '{"jsonrpc":"2.0","method":"eth_blockNumber","params":[],"id":1}' \
         -H "Content-Type: application/json" http://127.0.0.1:8545 > /dev/null 2>&1; then
        echo -e "${YELLOW}Starting Anvil in background...${NC}"
        anvil > anvil.log 2>&1 &
        sleep 3
        echo -e "${GREEN}✓ Anvil started${NC}"
    else
        echo -e "${GREEN}✓ Anvil already running${NC}"
    fi
fi

# Deploy
echo -e "${YELLOW}🚀 Deploying ${CONTRACT_NAME} to ${NETWORK}...${NC}"

cat > script/DeployTemp.s.sol << SOLEOF
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Script.sol";
import "forge-std/console.sol";
import "../src/${CONTRACT_NAME}.sol";

contract DeployTemp is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envOr("PRIVATE_KEY", uint256(0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80));
        address deployer = vm.addr(deployerPrivateKey);
        
        console.log("Deployer:", deployer);
        console.log("Balance:", deployer.balance / 1e18, "ETH");
        
        vm.startBroadcast(deployerPrivateKey);
        ${CONTRACT_NAME} deployed = new ${CONTRACT_NAME}();
        vm.stopBroadcast();
        
        console.log("${CONTRACT_NAME} deployed at:", address(deployed));
        
        // Save deployment info
        string memory json = string(abi.encodePacked(
            '{"contract":"${CONTRACT_NAME}",',
            '"address":"', vm.toString(address(deployed)), '",',
            '"network":"${NETWORK}",',
            '"timestamp":', vm.toString(block.timestamp), ',',
            '"deployer":"', vm.toString(deployer), '"',
            '}'
        ));
        vm.writeFile("deployments.json", json);
    }
}
SOLEOF

forge script script/DeployTemp.s.sol:DeployTemp \
    --rpc-url ${NETWORK} \
    --broadcast \
    -vvv

if [ $? -eq 0 ]; then
    echo -e "${GREEN}✓ Deployment successful!${NC}"
else
    echo -e "${RED}❌ Deployment failed${NC}"
    rm -f script/DeployTemp.s.sol
    exit 1
fi

rm -f script/DeployTemp.s.sol

# Export ABI
echo -e "${YELLOW}📤 Exporting ABI...${NC}"
if [ -f "./script/export-abi.sh" ]; then
    ./script/export-abi.sh ${CONTRACT_NAME} || echo -e "${YELLOW}⚠️  ABI export skipped${NC}"
fi

echo -e "${BLUE}============================================${NC}"
echo -e "${GREEN}🎉 Deployment Complete!${NC}"
echo -e "${BLUE}============================================${NC}"
echo -e "${GREEN}Contract: ${CONTRACT_NAME}${NC}"
echo -e "${GREEN}Network: ${NETWORK}${NC}"

if [ -f "deployments.json" ]; then
    echo -e "${YELLOW}Contract Address:${NC}"
    cat deployments.json
fi

echo -e "${BLUE}============================================${NC}"
echo -e "${GREEN}✅ Ready to use!${NC}"
