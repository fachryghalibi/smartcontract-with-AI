#!/bin/bash

set -e

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
RED='\033[0;31m'
NC='\033[0m'

echo -e "${CYAN}"
echo "╔════════════════════════════════════════════════════╗"
echo "║                                                    ║"
echo "║        🎨 Frontend Setup - Dynamic UI System      ║"
echo "║                                                    ║"
echo "╚════════════════════════════════════════════════════╝"
echo -e "${NC}"
echo ""

# Check if frontend exists
if [ -d "frontend" ]; then
    echo -e "${YELLOW}⚠️  Frontend folder already exists.${NC}"
    echo -e "${YELLOW}   Setup components only? (y/n)${NC}"
    read -p "> " SETUP_ONLY
    
    if [ "$SETUP_ONLY" = "y" ] || [ "$SETUP_ONLY" = "Y" ]; then
        cd frontend
        echo -e "${BLUE}📦 Setting up components in existing frontend...${NC}"
    else
        echo -e "${YELLOW}   Recreate entire frontend? (y/n)${NC}"
        read -p "> " RECREATE
        
        if [ "$RECREATE" = "y" ] || [ "$RECREATE" = "Y" ]; then
            echo -e "${YELLOW}Backing up existing frontend...${NC}"
            mv frontend frontend.backup.$(date +%s)
            echo -e "${GREEN}✓ Backup created${NC}"
            
            # Create new
            echo -e "${BLUE}📦 Creating Vite + React + TypeScript project...${NC}"
            npm create vite@latest frontend -- --template react-ts
            cd frontend
            
            echo ""
            echo -e "${BLUE}📥 Installing dependencies...${NC}"
            npm install
            
            echo ""
            echo -e "${BLUE}📥 Installing ethers.js v6...${NC}"
            npm install ethers@6
        else
            cd frontend
        fi
    fi
else
    # Create new
    echo -e "${BLUE}📦 Creating Vite + React + TypeScript project...${NC}"
    npm create vite@latest frontend -- --template react-ts
    cd frontend
    
    echo ""
    echo -e "${BLUE}📥 Installing dependencies...${NC}"
    npm install
    
    echo ""
    echo -e "${BLUE}📥 Installing ethers.js v6...${NC}"
    npm install ethers@6
fi

# Create folder structure
echo ""
echo -e "${BLUE}📁 Creating folder structure...${NC}"
mkdir -p src/contracts
mkdir -p src/components
mkdir -p src/utils
mkdir -p src/hooks
mkdir -p public/contracts

echo -e "${GREEN}✓ Folders created${NC}"

# Create DynamicContract component (WITH ANVIL WALLET - NO METAMASK NEEDED)
echo ""
echo -e "${BLUE}📝 Creating DynamicContract.tsx (Anvil Wallet Mode)...${NC}"

cat > src/components/DynamicContract.tsx << 'TSXEOF'
import { useState, useEffect } from 'react';
import { ethers } from 'ethers';

interface DeploymentInfo {
  contract: string;
  address: string;
  network: string;
  timestamp: number;
  deployer: string;
}

interface FunctionItem {
  name: string;
  inputs: any[];
  outputs: any[];
  stateMutability: string;
}

export default function DynamicContract() {
  const [deployment, setDeployment] = useState<DeploymentInfo | null>(null);
  const [abi, setAbi] = useState<any[]>([]);
  const [contract, setContract] = useState<ethers.Contract | null>(null);
  const [functions, setFunctions] = useState<{ read: FunctionItem[]; write: FunctionItem[] }>({ read: [], write: [] });
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [inputs, setInputs] = useState<Record<string, string[]>>({});
  const [results, setResults] = useState<Record<string, any>>({});
  const [executing, setExecuting] = useState<Record<string, boolean>>({});
  const [walletAddress, setWalletAddress] = useState<string>('');

  useEffect(() => {
    loadContract();
  }, []);

  async function loadContract() {
    try {
      setLoading(true);

      const deploymentRes = await fetch('/deployments.json');
      if (!deploymentRes.ok) throw new Error('deployments.json not found');
      const deploymentData = await deploymentRes.json();
      setDeployment(deploymentData);

      const abiRes = await fetch(`/contracts/${deploymentData.contract}.json`);
      if (!abiRes.ok) throw new Error(`ABI file not found: /contracts/${deploymentData.contract}.json`);
      const abiData = await abiRes.json();
      const contractAbi = abiData.abi || abiData;
      setAbi(contractAbi);

      // Setup provider with Anvil default account (no MetaMask needed)
      const provider = new ethers.JsonRpcProvider('http://127.0.0.1:8545');
      
      // Use Anvil's default account #0 for signing transactions
      const wallet = new ethers.Wallet(
        '0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80',
        provider
      );
      
      setWalletAddress(wallet.address);
      
      const contractInstance = new ethers.Contract(deploymentData.address, contractAbi, wallet);
      setContract(contractInstance);

      const readFns: FunctionItem[] = [];
      const writeFns: FunctionItem[] = [];

      contractAbi.forEach((item: any) => {
        if (item.type === 'function') {
          const fn: FunctionItem = {
            name: item.name,
            inputs: item.inputs || [],
            outputs: item.outputs || [],
            stateMutability: item.stateMutability,
          };

          if (item.stateMutability === 'view' || item.stateMutability === 'pure') {
            readFns.push(fn);
          } else {
            writeFns.push(fn);
          }
        }
      });

      setFunctions({ read: readFns, write: writeFns });
      setError(null);
    } catch (err: any) {
      setError(err.message);
      console.error('Error loading contract:', err);
    } finally {
      setLoading(false);
    }
  }

  function handleInputChange(funcName: string, index: number, value: string) {
    setInputs((prev) => ({
      ...prev,
      [funcName]: {
        ...(prev[funcName] || []),
        [index]: value,
      },
    }));
  }

  async function callReadFunction(func: FunctionItem) {
    if (!contract) return;
    
    setExecuting((prev) => ({ ...prev, [func.name]: true }));
    
    try {
      const args = func.inputs.map((input, idx) => {
        const value = inputs[func.name]?.[idx] || '';
        return parseValue(value, input.type);
      });

      const result = await contract[func.name](...args);
      
      const formatted = func.outputs.length === 1
        ? formatValue(result, func.outputs[0].type)
        : result.map((r: any, idx: number) => formatValue(r, func.outputs[idx].type)).join(', ');
      
      setResults((prev) => ({
        ...prev,
        [func.name]: { success: true, data: formatted },
      }));
    } catch (err: any) {
      setResults((prev) => ({
        ...prev,
        [func.name]: { success: false, error: err.message },
      }));
    } finally {
      setExecuting((prev) => ({ ...prev, [func.name]: false }));
    }
  }

  async function callWriteFunction(func: FunctionItem) {
    if (!contract) return;
    
    setExecuting((prev) => ({ ...prev, [func.name]: true }));
    
    try {
      const args = func.inputs.map((input, idx) => {
        const value = inputs[func.name]?.[idx] || '';
        return parseValue(value, input.type);
      });

      const tx = await contract[func.name](...args);
      const receipt = await tx.wait();
      
      setResults((prev) => ({
        ...prev,
        [func.name]: { 
          success: true, 
          data: `Transaction: ${tx.hash}`,
          receipt 
        },
      }));
    } catch (err: any) {
      setResults((prev) => ({
        ...prev,
        [func.name]: { success: false, error: err.message },
      }));
    } finally {
      setExecuting((prev) => ({ ...prev, [func.name]: false }));
    }
  }

  function parseValue(value: string, type: string): any {
    if (!value) return type.includes('[]') ? [] : '';
    
    if (type.includes('uint') || type.includes('int')) {
      return ethers.toBigInt(value);
    }
    if (type === 'bool') {
      return value === 'true';
    }
    if (type.includes('[]')) {
      return JSON.parse(value);
    }
    return value;
  }

  function formatValue(value: any, type: string): string {
    if (type.includes('uint') || type.includes('int')) {
      return value.toString();
    }
    if (typeof value === 'object') {
      return JSON.stringify(value);
    }
    return String(value);
  }

  if (loading) {
    return (
      <div className="min-h-screen bg-gradient-to-br from-blue-50 to-indigo-100 flex items-center justify-center">
        <div className="text-center">
          <div className="animate-spin rounded-full h-16 w-16 border-b-4 border-indigo-600 mx-auto mb-4"></div>
          <p className="text-gray-600 font-medium">Loading Contract...</p>
        </div>
      </div>
    );
  }

  if (error) {
    return (
      <div className="min-h-screen bg-gradient-to-br from-red-50 to-orange-100 flex items-center justify-center p-4">
        <div className="bg-white rounded-lg shadow-xl p-8 max-w-md">
          <div className="text-red-600 text-5xl mb-4">⚠️</div>
          <h2 className="text-2xl font-bold text-gray-800 mb-2">Error Loading Contract</h2>
          <p className="text-gray-600 mb-4 text-sm">{error}</p>
          <div className="text-left text-xs text-gray-500 mb-4 bg-gray-50 p-3 rounded">
            <p className="font-semibold mb-2">Troubleshooting:</p>
            <p>1. Check if Anvil is running: <code>anvil</code></p>
            <p>2. Deploy contract: <code>./quick-deploy.sh</code></p>
            <p>3. Verify files exist:</p>
            <p className="ml-3">- /deployments.json</p>
            <p className="ml-3">- /contracts/[ContractName].json</p>
          </div>
          <button 
            onClick={loadContract}
            className="w-full bg-indigo-600 text-white py-2 px-4 rounded-lg hover:bg-indigo-700 transition"
          >
            Retry
          </button>
        </div>
      </div>
    );
  }

  return (
    <div className="min-h-screen bg-gradient-to-br from-blue-50 via-indigo-50 to-purple-50 py-8 px-4">
      <div className="max-w-7xl mx-auto">
        
        <div className="bg-white rounded-2xl shadow-xl p-8 mb-8">
          <div className="flex items-center justify-between mb-4">
            <div>
              <h1 className="text-4xl font-bold text-gray-800 mb-2">
                🚀 {deployment?.contract || 'Smart Contract'}
              </h1>
              <p className="text-gray-500">LLM-Generated Smart Contract - Auto-Generated UI</p>
            </div>
            <div className="text-right">
              <p className="text-xs text-gray-500 mb-1">Connected Wallet</p>
              <p className="text-sm font-mono text-green-600 bg-green-50 px-3 py-1 rounded">
                {walletAddress.slice(0, 6)}...{walletAddress.slice(-4)}
              </p>
            </div>
          </div>
          
          <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
            <div className="bg-blue-50 rounded-lg p-4">
              <p className="text-xs text-gray-600 mb-1 font-semibold">Contract Address</p>
              <p className="text-sm font-mono text-gray-800 break-all">{deployment?.address}</p>
            </div>
            <div className="bg-green-50 rounded-lg p-4">
              <p className="text-xs text-gray-600 mb-1 font-semibold">Network</p>
              <p className="text-sm font-medium text-gray-800">{deployment?.network}</p>
            </div>
            <div className="bg-purple-50 rounded-lg p-4">
              <p className="text-xs text-gray-600 mb-1 font-semibold">Deployer</p>
              <p className="text-sm font-mono text-gray-800 break-all">{deployment?.deployer.slice(0, 10)}...</p>
            </div>
          </div>
        </div>

        <div className="grid grid-cols-1 lg:grid-cols-2 gap-8">
          
          <div className="bg-white rounded-2xl shadow-xl p-6">
            <h2 className="text-2xl font-bold text-gray-800 mb-6">
              📖 Read Functions ({functions.read.length})
            </h2>
            
            {functions.read.length === 0 ? (
              <p className="text-gray-500 text-center py-8">No read functions found</p>
            ) : (
              <div className="space-y-4">
                {functions.read.map((func) => (
                  <div key={func.name} className="border border-gray-200 rounded-xl p-4 hover:border-blue-300 transition">
                    <h3 className="font-semibold text-gray-800 mb-3">{func.name}()</h3>
                    
                    {func.inputs.map((input, idx) => (
                      <div key={idx} className="mb-2">
                        <label className="block text-xs text-gray-600 mb-1 font-medium">
                          {input.name || `param${idx}`} <span className="text-gray-400">({input.type})</span>
                        </label>
                        <input
                          type="text"
                          value={inputs[func.name]?.[idx] || ''}
                          onChange={(e) => handleInputChange(func.name, idx, e.target.value)}
                          className="w-full px-3 py-2 border rounded-lg text-sm focus:ring-2 focus:ring-blue-300 focus:border-blue-300 transition"
                          placeholder={`Enter ${input.type}`}
                        />
                      </div>
                    ))}
                    
                    <button
                      onClick={() => callReadFunction(func)}
                      disabled={executing[func.name]}
                      className="w-full bg-blue-500 text-white py-2 rounded-lg mt-2 hover:bg-blue-600 disabled:bg-gray-400 disabled:cursor-not-allowed transition"
                    >
                      {executing[func.name] ? '⏳ Loading...' : '🔍 Query'}
                    </button>
                    
                    {results[func.name] && (
                      <div className={`mt-3 p-3 rounded-lg text-sm ${
                        results[func.name].success ? 'bg-green-50 border border-green-200' : 'bg-red-50 border border-red-200'
                      }`}>
                        <p className="font-mono break-all text-xs">
                          {results[func.name].success 
                            ? `✅ ${results[func.name].data}`
                            : `❌ Error: ${results[func.name].error}`}
                        </p>
                      </div>
                    )}
                  </div>
                ))}
              </div>
            )}
          </div>

          <div className="bg-white rounded-2xl shadow-xl p-6">
            <h2 className="text-2xl font-bold text-gray-800 mb-6">
              ✍️ Write Functions ({functions.write.length})
            </h2>
            
            {functions.write.length === 0 ? (
              <p className="text-gray-500 text-center py-8">No write functions found</p>
            ) : (
              <div className="space-y-4">
                {functions.write.map((func) => (
                  <div key={func.name} className="border border-gray-200 rounded-xl p-4 hover:border-purple-300 transition">
                    <h3 className="font-semibold text-gray-800 mb-3">{func.name}()</h3>
                    
                    {func.inputs.map((input, idx) => (
                      <div key={idx} className="mb-2">
                        <label className="block text-xs text-gray-600 mb-1 font-medium">
                          {input.name || `param${idx}`} <span className="text-gray-400">({input.type})</span>
                        </label>
                        <input
                          type="text"
                          value={inputs[func.name]?.[idx] || ''}
                          onChange={(e) => handleInputChange(func.name, idx, e.target.value)}
                          className="w-full px-3 py-2 border rounded-lg text-sm focus:ring-2 focus:ring-purple-300 focus:border-purple-300 transition"
                          placeholder={`Enter ${input.type}`}
                        />
                      </div>
                    ))}
                    
                    <button
                      onClick={() => callWriteFunction(func)}
                      disabled={executing[func.name]}
                      className="w-full bg-purple-500 text-white py-2 rounded-lg mt-2 hover:bg-purple-600 disabled:bg-gray-400 disabled:cursor-not-allowed transition"
                    >
                      {executing[func.name] ? '⏳ Processing...' : '📝 Execute'}
                    </button>
                    
                    {results[func.name] && (
                      <div className={`mt-3 p-3 rounded-lg text-sm ${
                        results[func.name].success ? 'bg-green-50 border border-green-200' : 'bg-red-50 border border-red-200'
                      }`}>
                        <p className="font-mono text-xs break-all">
                          {results[func.name].success 
                            ? `✅ ${results[func.name].data}`
                            : `❌ Error: ${results[func.name].error}`}
                        </p>
                      </div>
                    )}
                  </div>
                ))}
              </div>
            )}
          </div>
        </div>

        <div className="mt-6 bg-gradient-to-r from-indigo-50 to-purple-50 rounded-xl p-6 border border-indigo-100">
          <h3 className="text-lg font-bold text-gray-800 mb-2">🤖 DSL-Generated Smart Contract</h3>
          <p className="text-sm text-gray-600">
            This interface was automatically generated from your smart contract ABI. 
            All functions are dynamically detected and rendered without manual frontend coding.
          </p>
        </div>
      </div>
    </div>
  );
}
TSXEOF

echo -e "${GREEN}✓ DynamicContract.tsx created (with Anvil wallet support)${NC}"

# Update App.tsx
echo ""
echo -e "${BLUE}📝 Updating App.tsx...${NC}"

cat > src/App.tsx << 'TSXEOF'
import DynamicContract from './components/DynamicContract'

function App() {
  return <DynamicContract />
}

export default App
TSXEOF

echo -e "${GREEN}✓ App.tsx updated${NC}"

# Add TypeScript declarations for window.ethereum
echo ""
echo -e "${BLUE}📝 Adding TypeScript declarations...${NC}"

cat >> src/vite-env.d.ts << 'TYPEEOF'

// Ethereum provider type declaration
interface Window {
  ethereum?: {
    request: (args: { method: string; params?: any[] }) => Promise<any>;
    on?: (event: string, callback: (...args: any[]) => void) => void;
    removeListener?: (event: string, callback: (...args: any[]) => void) => void;
    isMetaMask?: boolean;
  };
}
TYPEEOF

echo -e "${GREEN}✓ TypeScript declarations added${NC}"

# Update vite.config.ts
echo ""
echo -e "${BLUE}📝 Updating vite.config.ts...${NC}"

cat > vite.config.ts << 'TSEOF'
import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'

export default defineConfig({
  plugins: [react()],
  server: {
    port: 5173,
    fs: {
      allow: ['..']
    }
  },
  publicDir: 'public'
})
TSEOF

echo -e "${GREEN}✓ vite.config.ts updated${NC}"

# Done
cd ..

echo ""
echo -e "${CYAN}"
echo "╔════════════════════════════════════════════════════╗"
echo "║                                                    ║"
echo "║           ✅ FRONTEND SETUP COMPLETE!              ║"
echo "║                                                    ║"
echo "╚════════════════════════════════════════════════════╝"
echo -e "${NC}"
echo ""

echo -e "${GREEN}✅ Created/Updated:${NC}"
echo "   ✓ src/components/DynamicContract.tsx (Anvil Wallet Mode)"
echo "   ✓ src/App.tsx"
echo "   ✓ src/vite-env.d.ts (with Window.ethereum type)"
echo "   ✓ vite.config.ts"
echo "   ✓ Folder structure"
echo ""

echo -e "${BLUE}🎯 Next Steps:${NC}"
echo ""
echo -e "${YELLOW}   1. Deploy a contract:${NC}"
echo "      ./quick-deploy.sh"
echo ""
echo -e "${YELLOW}   2. Start frontend:${NC}"
echo "      cd frontend && npm run dev"
echo ""
echo -e "${YELLOW}   3. Open browser:${NC}"
echo "      http://localhost:5173"
echo ""

echo -e "${GREEN}✨ UI will automatically adapt to any contract! ✨${NC}"
echo -e "${CYAN}🔥 No MetaMask needed - Uses Anvil wallet automatically! 🔥${NC}"
echo ""
