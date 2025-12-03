#!/bin/bash

# ============================================
# ABI Export Script for Frontend
# ============================================

set -e

CONTRACT_NAME=${1:-""}
FRONTEND_DIR="frontend/src/contracts"

# Colors
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

if [ -z "$CONTRACT_NAME" ]; then
    echo -e "${RED}Error: Contract name required${NC}"
    echo "Usage: ./script/export-abi.sh <ContractName>"
    exit 1
fi

echo -e "${YELLOW}Exporting ABI for ${CONTRACT_NAME}...${NC}"

# Create frontend directory if not exists
mkdir -p ${FRONTEND_DIR}

# Find the ABI file
ABI_FILE="out/${CONTRACT_NAME}.sol/${CONTRACT_NAME}.json"

if [ ! -f "$ABI_FILE" ]; then
    echo -e "${RED}Error: ABI file not found at ${ABI_FILE}${NC}"
    echo "Make sure the contract is compiled first (run: forge build)"
    exit 1
fi

# Check if jq is installed
if ! command -v jq &> /dev/null; then
    echo -e "${YELLOW}⚠️  jq not installed. Installing ABI as raw JSON...${NC}"
    cp ${ABI_FILE} ${FRONTEND_DIR}/${CONTRACT_NAME}.json
    echo -e "${GREEN}✓ Raw ABI exported to: ${FRONTEND_DIR}/${CONTRACT_NAME}.json${NC}"
    exit 0
fi

# Extract ABI from the compiled JSON
cat ${ABI_FILE} | jq '.abi' > ${FRONTEND_DIR}/${CONTRACT_NAME}.json

# Also create a TypeScript version with contract address
DEPLOYMENT_FILE="deployments.json"
if [ -f "$DEPLOYMENT_FILE" ]; then
    CONTRACT_ADDRESS=$(cat ${DEPLOYMENT_FILE} | jq -r '.address')
    
    # Create TypeScript file with ABI and address
    cat > ${FRONTEND_DIR}/${CONTRACT_NAME}.ts << TSEOF
// Auto-generated - DO NOT EDIT
// Generated at: $(date)
// Contract: ${CONTRACT_NAME}

export const ${CONTRACT_NAME}_ADDRESS = "${CONTRACT_ADDRESS}";

export const ${CONTRACT_NAME}_ABI = $(cat ${ABI_FILE} | jq '.abi') as const;

export interface ${CONTRACT_NAME}Contract {
  address: string;
  abi: typeof ${CONTRACT_NAME}_ABI;
}

export const ${CONTRACT_NAME}: ${CONTRACT_NAME}Contract = {
  address: ${CONTRACT_NAME}_ADDRESS,
  abi: ${CONTRACT_NAME}_ABI,
};
TSEOF

    echo -e "${GREEN}✓ Exported ABI to: ${FRONTEND_DIR}/${CONTRACT_NAME}.ts${NC}"
    echo -e "${GREEN}✓ Contract Address: ${CONTRACT_ADDRESS}${NC}"
else
    echo -e "${YELLOW}⚠️  Deployment file not found, exporting ABI only${NC}"
fi

echo -e "${GREEN}✓ ABI export completed!${NC}"
