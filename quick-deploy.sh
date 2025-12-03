#!/bin/bash

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
CYAN='\033[0;36m'
NC='\033[0m'

clear

echo -e "${CYAN}"
echo "╔════════════════════════════════════════════════════╗"
echo "║                                                    ║"
echo "║     🚀 Quick Deploy - Copy-Paste Smart Contract   ║"
echo "║                                                    ║"
echo "╚════════════════════════════════════════════════════╝"
echo -e "${NC}"

# Detect latest contract
echo -e "${YELLOW}🔍 Detecting latest contract...${NC}"
LATEST_CONTRACT=$(ls -t src/*.sol 2>/dev/null | grep -v "interface" | grep -v "library" | head -1)

if [ -z "$LATEST_CONTRACT" ]; then
    echo -e "${RED}❌ No contracts found in src/${NC}"
    echo ""
    echo -e "${YELLOW}📝 How to use:${NC}"
    echo "   1. Generate contract via ChatGPT/Claude"
    echo "   2. Copy the Solidity code"
    echo "   3. Create file: nano src/YourContract.sol"
    echo "   4. Paste and save"
    echo "   5. Run: ./quick-deploy.sh"
    exit 1
fi

CONTRACT_NAME=$(basename "$LATEST_CONTRACT" .sol)
MODIFIED_TIME=$(stat -c %y "$LATEST_CONTRACT" 2>/dev/null || stat -f "%Sm" "$LATEST_CONTRACT")

echo -e "${GREEN}✓ Found: ${CONTRACT_NAME}${NC}"
echo -e "${BLUE}  File: ${LATEST_CONTRACT}${NC}"
echo -e "${BLUE}  Modified: ${MODIFIED_TIME}${NC}"
echo ""

# Confirm
echo -e "${YELLOW}Deploy this contract? (y/n)${NC}"
read -p "> " CONFIRM

if [ "$CONFIRM" != "y" ] && [ "$CONFIRM" != "Y" ]; then
    echo -e "${RED}Cancelled.${NC}"
    exit 0
fi

echo ""
echo -e "${CYAN}════════════════════════════════════════════════════${NC}"
echo -e "${PURPLE}Starting deployment process...${NC}"
echo -e "${CYAN}════════════════════════════════════════════════════${NC}"
echo ""

# Check if Anvil is running
echo -e "${YELLOW}🔧 Checking Anvil...${NC}"
if ! curl -s -X POST --data '{"jsonrpc":"2.0","method":"eth_blockNumber","params":[],"id":1}' \
     -H "Content-Type: application/json" http://127.0.0.1:8545 > /dev/null 2>&1; then
    echo -e "${YELLOW}Starting Anvil in background...${NC}"
    anvil > anvil.log 2>&1 &
    ANVIL_PID=$!
    sleep 3
    echo -e "${GREEN}✓ Anvil started (PID: ${ANVIL_PID})${NC}"
else
    echo -e "${GREEN}✓ Anvil already running${NC}"
fi
echo ""

# Clean
echo -e "${YELLOW}🧹 Cleaning...${NC}"
forge clean > /dev/null 2>&1
echo -e "${GREEN}✓ Cleaned${NC}"
echo ""

# Build
echo -e "${YELLOW}🔨 Compiling ${CONTRACT_NAME}...${NC}"
forge build
if [ $? -eq 0 ]; then
    echo -e "${GREEN}✓ Compilation successful${NC}"
else
    echo -e "${RED}❌ Compilation failed!${NC}"
    echo ""
    echo -e "${YELLOW}Common issues:${NC}"
    echo "  - Check Solidity syntax"
    echo "  - Verify pragma version matches foundry.toml"
    echo "  - Check import paths"
    exit 1
fi
echo ""

# Generate deploy script
echo -e "${YELLOW}📝 Generating deploy script...${NC}"

cat > script/QuickDeploy.s.sol << SOLEOF
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";
import {${CONTRACT_NAME}} from "../src/${CONTRACT_NAME}.sol";

contract QuickDeploy is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envOr(
            "PRIVATE_KEY", 
            uint256(0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80)
        );
        address deployer = vm.addr(deployerPrivateKey);
        
        console.log("");
        console.log("=================================");
        console.log("Deploying: ${CONTRACT_NAME}");
        console.log("=================================");
        console.log("Deployer:", deployer);
        console.log("Balance:", deployer.balance / 1e18, "ETH");
        console.log("");
        
        vm.startBroadcast(deployerPrivateKey);
        ${CONTRACT_NAME} deployed = new ${CONTRACT_NAME}();
        vm.stopBroadcast();
        
        console.log("=================================");
        console.log("Deployment Success!");
        console.log("=================================");
        console.log("Contract:", "${CONTRACT_NAME}");
        console.log("Address:", address(deployed));
        console.log("Network: localhost");
        console.log("=================================");
        console.log("");
        
        // Save deployment
        string memory json = string(abi.encodePacked(
            '{"contract":"${CONTRACT_NAME}",',
            '"address":"', vm.toString(address(deployed)), '",',
            '"network":"localhost",',
            '"timestamp":', vm.toString(block.timestamp), ',',
            '"deployer":"', vm.toString(deployer), '"',
            '}'
        ));
        vm.writeFile("deployments.json", json);
    }
}
SOLEOF

echo -e "${GREEN}✓ Deploy script generated${NC}"
echo ""

# Deploy
echo -e "${YELLOW}🚀 Deploying to localhost...${NC}"
echo ""

forge script script/QuickDeploy.s.sol:QuickDeploy \
    --rpc-url http://127.0.0.1:8545 \
    --broadcast \
    --via-ir 2>&1 | grep -E "(Deploying|Deployer|Balance|Contract|Address|Network|Success|Error|Failed)" || true

if [ $? -ne 0 ]; then
    echo ""
    echo -e "${RED}❌ Deployment failed!${NC}"
    rm -f script/QuickDeploy.s.sol
    exit 1
fi

echo ""
echo -e "${GREEN}✓ Deployment successful!${NC}"
echo ""

# Cleanup
rm -f script/QuickDeploy.s.sol

# Export ABI
# Export ABI
echo -e "${YELLOW}📤 Exporting ABI to frontend...${NC}"

# Create necessary directories
mkdir -p frontend/src/contracts
mkdir -p frontend/public/contracts

ABI_FILE="out/${CONTRACT_NAME}.sol/${CONTRACT_NAME}.json"

if [ -f "$ABI_FILE" ]; then
    # Copy ABI to public/contracts (CRITICAL: for runtime fetch)
    cp "$ABI_FILE" "frontend/public/contracts/${CONTRACT_NAME}.json"
    echo -e "${GREEN}✓ ABI copied to public/contracts/${NC}"
    
    # Copy deployments.json to public (CRITICAL!)
    if [ -f "deployments.json" ]; then
        cp deployments.json frontend/public/
        echo -e "${GREEN}✓ deployments.json copied to public/${NC}"
    else
        echo -e "${RED}❌ deployments.json not found!${NC}"
    fi
    
    # Optional: Copy ABI to src/contracts (for TypeScript imports)
    cp "$ABI_FILE" "frontend/src/contracts/${CONTRACT_NAME}.json"
    echo -e "${GREEN}✓ ABI copied to src/contracts/ (optional)${NC}"
    
    # Optional: Create TypeScript constants file
    if [ -f "deployments.json" ]; then
        CONTRACT_ADDRESS=$(cat deployments.json | grep -o '"address":"[^"]*"' | cut -d'"' -f4)
        
        cat > "frontend/src/contracts/${CONTRACT_NAME}.ts" << TSEOF
// Auto-generated - DO NOT EDIT
// Generated at: $(date)

export const ${CONTRACT_NAME}_ADDRESS = "${CONTRACT_ADDRESS}";

// Import ABI from JSON file
import abiData from './${CONTRACT_NAME}.json';
export const ${CONTRACT_NAME}_ABI = (abiData.abi || abiData) as const;
TSEOF
        echo -e "${GREEN}✓ TypeScript constants generated${NC}"
    fi
else
    echo -e "${RED}❌ ABI file not found: ${ABI_FILE}${NC}"
fi

echo ""

# Summary
echo -e "${CYAN}"
echo "╔════════════════════════════════════════════════════╗"
echo "║                                                    ║"
echo "║              ✅ DEPLOYMENT COMPLETE!               ║"
echo "║                                                    ║"
echo "╚════════════════════════════════════════════════════╝"
echo -e "${NC}"

if [ -f "deployments.json" ]; then
    echo -e "${GREEN}📋 Deployment Info:${NC}"
    cat deployments.json | sed 's/^/   /'
    echo ""
fi

echo -e "${BLUE}📂 Files Updated:${NC}"
echo "   ✓ deployments.json"
echo "   ✓ frontend/src/contracts/${CONTRACT_NAME}.json"
echo "   ✓ frontend/src/contracts/${CONTRACT_NAME}.ts"
echo ""

echo -e "${PURPLE}🎨 Next Steps:${NC}"
echo ""
echo -e "${CYAN}   1. Start frontend:${NC}"
echo "      cd frontend && npm run dev"
echo ""
echo -e "${CYAN}   2. Open browser:${NC}"
echo "      http://localhost:5173"
echo ""
echo -e "${CYAN}   3. UI will automatically adapt to your new contract!${NC}"
echo ""

echo -e "${GREEN}Happy coding! 🚀${NC}"
echo ""
