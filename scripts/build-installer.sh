#!/usr/bin/env bash
# build-installer.sh — Assembles the OmniProxy v2.0 installer tarball
# Run this on the build machine to produce: omniproxy-v2-installer.tar.gz

set -euo pipefail

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'

info()  { echo -e "${CYAN}[INFO]${NC} $*"; }
ok()    { echo -e "${GREEN}[ OK ]${NC} $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC} $*"; }
fail()  { echo -e "${RED}[FAIL]${NC} $*"; exit 1; }

WORKTREE="/tmp/omniproxy-installer"
OUTPUT="/home/z/my-project/download/omniproxy-v2-installer.tar.gz"

# Clean previous build
rm -rf "$WORKTREE"
mkdir -p "$WORKTREE/omniproxy-v2"
cd "$WORKTREE/omniproxy-v2"

# ============================================================
# 1. Install script
# ============================================================
cat > install.sh << 'INSTALLER_EOF'
#!/usr/bin/env bash
#
# ============================================================================
#  OmniProxy v2.0 — Interactive Flowchart Installer
#  Compatible: Ubuntu 20.04 / 22.04 / 24.04 (amd64 / arm64)
# ============================================================================
#
set -euo pipefail

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'

info()  { echo -e "${CYAN}[INFO]${NC} $*"; }
ok()    { echo -e "${GREEN}[ OK ]${NC} $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC} $*"; }
fail()  { echo -e "${RED}[FAIL]${NC} $*"; exit 1; }

INSTALL_DIR="/opt/omniproxy-v2"
SERVICE_NAME="omniproxy"
PORT="${OMNIPROXY_PORT:-3000}"
NODE_MAJOR=22

echo ""
echo -e "${CYAN}============================================================${NC}"
echo -e "${CYAN}  OmniProxy v2.0 — Interactive Flowchart Installer${NC}"
echo -e "${CYAN}  Target: Ubuntu 20.04+ (amd64/arm64)${NC}"
echo -e "${CYAN}============================================================${NC}"
echo ""

# ------------------------------------------------------------------
# Pre-flight checks
# ------------------------------------------------------------------
info "Running pre-flight checks..."

# Must be root
if [[ $EUID -ne 0 ]]; then
  fail "This installer must be run as root (use sudo)."
fi

# Must be Ubuntu/Debian
if ! command -v apt-get &>/dev/null; then
  fail "apt-get not found. This installer only supports Debian/Ubuntu."
fi

distro=$(lsb_release -ds 2>/dev/null || cat /etc/os-release 2>/dev/null | grep PRETTY_NAME | cut -d'"' -f2)
info "Detected OS: $distro"
arch=$(uname -m)
info "Architecture: $arch"

# ------------------------------------------------------------------
# 1. System dependencies
# ------------------------------------------------------------------
info "Installing system dependencies..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq curl ca-certificates gnupg build-essential lsb-release > /dev/null
ok "System packages installed."

# ------------------------------------------------------------------
# 2. Node.js 22.x via NodeSource
# ------------------------------------------------------------------
info "Setting up Node.js ${NODE_MAJOR}.x..."
if command -v node &>/dev/null && node -v | grep -q "v${NODE_MAJOR}."; then
  ok "Node.js $(node -v) already installed."
else
  # Remove old NodeSource repo if present
  rm -f /etc/apt/sources.list.d/nodesource.list
  rm -f /etc/apt/keyrings/nodesource.gpg

  mkdir -p /etc/apt/keyrings
  curl -fsSL "https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key" | gpg --dearmor -o /etc/apt/keyrings/nodesource.gpg
  echo "deb [signed-by=/etc/apt/keyrings/nodesource.gpg] https://deb.nodesource.com/node_${NODE_MAJOR}.x nodistro main" > /etc/apt/sources.list.d/nodesource.list
  apt-get update -qq
  apt-get install -y -qq nodejs > /dev/null
  ok "Node.js $(node -v) installed."
fi

npm_version=$(npm -v)
info "npm v${npm_version}"

# ------------------------------------------------------------------
# 3. Deploy application files
# ------------------------------------------------------------------
info "Deploying OmniProxy v2.0 to ${INSTALL_DIR}..."
mkdir -p "$INSTALL_DIR"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cp -r "$SCRIPT_DIR/src" "$INSTALL_DIR/src"
cp -r "$SCRIPT_DIR/public" "$INSTALL_DIR/public"
cp "$SCRIPT_DIR/package.json" "$INSTALL_DIR/"
cp "$SCRIPT_DIR/next.config.ts" "$INSTALL_DIR/"
cp "$SCRIPT_DIR/tsconfig.json" "$INSTALL_DIR/"
cp "$SCRIPT_DIR/postcss.config.mjs" "$INSTALL_DIR/"

# Create .env.local
cat > "$INSTALL_DIR/.env.local" << ENV_EOF
# OmniProxy v2.0 — Environment Configuration
# Set this to your Go proxy's URL for live metrics (leave empty for demo mode)
NEXT_PUBLIC_PROXY_URL=${NEXT_PUBLIC_PROXY_URL:-http://localhost:8080}

# Server port (default: 3000)
PORT=${PORT}
ENV_EOF

ok "Application files deployed."

# ------------------------------------------------------------------
# 4. Install npm dependencies
# ------------------------------------------------------------------
info "Installing npm dependencies (this may take a few minutes)..."
cd "$INSTALL_DIR"
npm ci --production=false 2>&1 | tail -5
ok "Dependencies installed."

# ------------------------------------------------------------------
# 5. Build the application
# ------------------------------------------------------------------
info "Building OmniProxy v2.0..."
cd "$INSTALL_DIR"
NODE_OPTIONS='--max-old-space-size=4096' npx next build 2>&1 | tail -10

# Copy static assets for standalone output
if [[ -d "$INSTALL_DIR/.next/standalone" ]]; then
  cp -r "$INSTALL_DIR/.next/static" "$INSTALL_DIR/.next/standalone/.next/" 2>/dev/null || true
  cp -r "$INSTALL_DIR/public" "$INSTALL_DIR/.next/standalone/" 2>/dev/null || true
  ok "Production build complete (standalone mode)."
else
  ok "Production build complete (static export)."
fi

# ------------------------------------------------------------------
# 6. Create systemd service
# ------------------------------------------------------------------
info "Setting up systemd service..."

if [[ -d "$INSTALL_DIR/.next/standalone" ]]; then
  SERVER_CMD="$INSTALL_DIR/.next/standalone/server.js"
else
  npm install -g serve 2>/dev/null || true
  SERVER_CMD="serve $INSTALL_DIR/out -l ${PORT}"
fi

cat > "/etc/systemd/system/${SERVICE_NAME}.service" << SERVICE_EOF
[Unit]
Description=OmniProxy v2.0 Interactive Flowchart
After=network.target

[Service]
Type=simple
WorkingDirectory=$INSTALL_DIR
ExecStart=/usr/bin/node $SERVER_CMD
Environment=NODE_ENV=production
Environment=PORT=${PORT}
Restart=on-failure
RestartSec=5
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
SERVICE_EOF

systemctl daemon-reload
systemctl enable "$SERVICE_NAME" > /dev/null
ok "Systemd service '${SERVICE_NAME}' created and enabled."

# ------------------------------------------------------------------
# 7. Start the service
# ------------------------------------------------------------------
info "Starting OmniProxy v2.0..."
systemctl start "$SERVICE_NAME"
sleep 2

if systemctl is-active --quiet "$SERVICE_NAME"; then
  ok "Service is running!"
else
  warn "Service did not start. Check logs: journalctl -u ${SERVICE_NAME} -n 50"
fi

# ------------------------------------------------------------------
# 8. Firewall (optional)
# ------------------------------------------------------------------
if command -v ufw &>/dev/null && ufw status | grep -q "active"; then
  info "UFW firewall detected — allowing port ${PORT}..."
  ufw allow "${PORT}/tcp" > /dev/null 2>&1 || true
  ok "Port ${PORT} opened in UFW."
fi

# ------------------------------------------------------------------
# Done!
# ------------------------------------------------------------------
echo ""
echo -e "${GREEN}============================================================${NC}"
echo -e "${GREEN}  Installation Complete!${NC}"
echo -e "${GREEN}============================================================${NC}"
echo ""
echo -e "  ${CYAN}App URL:${NC}     http://$(hostname -I 2>/dev/null | awk '{print $1}' || echo 'localhost'):${PORT}"
echo -e "  ${CYAN}Install dir:${NC} ${INSTALL_DIR}"
echo -e "  ${CYAN}Service:${NC}     systemctl ${SERVICE_NAME} {start|stop|restart|status}"
echo -e "  ${CYAN}Logs:${NC}        journalctl -u ${SERVICE_NAME} -f"
echo -e "  ${CYAN}Uninstall:${NC}   systemctl stop ${SERVICE_NAME} && systemctl disable ${SERVICE_NAME} && rm -rf ${INSTALL_DIR} /etc/systemd/system/${SERVICE_NAME}.service && systemctl daemon-reload"
echo ""
echo -e "  ${YELLOW}Tip:${NC} Set NEXT_PUBLIC_PROXY_URL in ${INSTALL_DIR}/.env.local"
echo -e "        to point to your Go proxy for live metrics."
echo -e "  ${YELLOW}Tip:${NC} Rebuild after changing .env.local: cd ${INSTALL_DIR} && npm run build"
echo ""
INSTALLER_EOF

chmod +x install.sh
ok "install.sh created"

# ============================================================
# 2. Slim package.json (only needed deps)
# ============================================================
cat > package.json << 'PKG_EOF'
{
  "name": "omniproxy-v2-flowchart",
  "version": "2.0.0",
  "private": true,
  "scripts": {
    "dev": "next dev -p 3000",
    "build": "next build",
    "start": "NODE_ENV=production node .next/standalone/server.js",
    "lint": "eslint ."
  },
  "dependencies": {
    "@react-three/drei": "^10.7.7",
    "@react-three/fiber": "^9.6.1",
    "clsx": "^2.1.1",
    "framer-motion": "^12.42.2",
    "next": "^16.1.1",
    "react": "^19.0.0",
    "react-dom": "^19.0.0",
    "tailwind-merge": "^3.3.1",
    "three": "^0.185.1"
  },
  "devDependencies": {
    "@tailwindcss/postcss": "^4",
    "@types/node": "^22",
    "@types/react": "^19",
    "@types/react-dom": "^19",
    "@types/three": "^0.185.1",
    "tailwindcss": "^4",
    "tw-animate-css": "^1.3.5",
    "typescript": "^5"
  }
}
PKG_EOF
ok "package.json created"

# ============================================================
# 3. Config files
# ============================================================
cat > next.config.ts << 'NEXTCFG_EOF'
import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  output: "standalone",
  typescript: {
    ignoreBuildErrors: true,
  },
  reactStrictMode: false,
  transpilePackages: ["three"],
  images: {
    unoptimized: true,
  },
};

export default nextConfig;
NEXTCFG_EOF

cat > tsconfig.json << 'TSCFG_EOF'
{
  "compilerOptions": {
    "target": "ES2017",
    "lib": ["dom", "dom.iterable", "esnext"],
    "allowJs": true,
    "skipLibCheck": true,
    "strict": true,
    "noEmit": true,
    "noImplicitAny": false,
    "esModuleInterop": true,
    "module": "esnext",
    "moduleResolution": "bundler",
    "resolveJsonModule": true,
    "isolatedModules": true,
    "jsx": "react-jsx",
    "incremental": true,
    "plugins": [{"name": "next"}],
    "paths": {"@/*": ["./src/*"]}
  },
  "include": ["next-env.d.ts", "**/*.ts", "**/*.tsx", ".next/types/**/*.ts"],
  "exclude": ["node_modules"]
}
TSCFG_EOF

cat > postcss.config.mjs << 'PSCFG_EOF'
const config = {
  plugins: ["@tailwindcss/postcss"],
};

export default config;
PSCFG_EOF

cat > .gitignore << 'GITIGNORE_EOF'
node_modules/
.next/
out/
*.log
.env.local
.DS_Store
GITIGNORE_EOF

ok "Config files created"

# ============================================================
# 4. Source files — src/
# ============================================================
mkdir -p src/app src/components src/hooks src/lib public

# --- src/lib/types.ts ---
cat > src/lib/types.ts << 'EOF'
export interface KeyState {
  index: number;
  uses: number;
  failures: number;
  cooldown: string;
  last_used: string;
}

export interface ProviderMetrics {
  format: 'anthropic' | 'openai';
  available: number;
  total_keys: number;
  keys: KeyState[];
}

export interface MetricsResponse {
  requests: number;
  successes: number;
  failures: number;
  retries: number;
  fallbacks: number;
  uptime: string;
  providers: Record<string, ProviderMetrics>;
}

export interface HealthResponse {
  status: string;
  uptime: string;
  providers: number;
}

export type NodeType =
  | 'client'
  | 'server'
  | 'router'
  | 'keypool'
  | 'provider'
  | 'translation'
  | 'sse'
  | 'response';

export interface FlowNodeData {
  id: string;
  type: NodeType;
  title: string;
  subtitle: string;
  color: string;
  glowColor: string;
  icon: string;
  details?: string[];
}
EOF

# --- src/lib/constants.ts ---
cat > src/lib/constants.ts << 'EOF'
import type { FlowNodeData } from './types';

export const COLORS = {
  background: '#0a0a1a',
  backgroundEnd: '#1a0a2a',
  anthropic: '#ff6b35',
  openai: '#00d9a3',
  translation: '#a855f7',
  streaming: '#ffd700',
  error: '#ff3366',
  success: '#00ff88',
  text: '#ffffff',
  textDim: '#a0a0c0',
  cardBg: 'rgba(20, 20, 40, 0.8)',
  border: 'rgba(168, 85, 247, 0.3)',
};

export const FLOW_NODES: FlowNodeData[] = [
  {
    id: 'client',
    type: 'client' as const,
    title: 'Client Request',
    subtitle: 'POST /v1/messages',
    color: '#60a5fa',
    glowColor: 'rgba(96, 165, 250, 0.6)',
    icon: '\xF0\x9F\x93\xB1',
    details: ['Claude Code CLI', 'Codex CLI', 'Any Anthropic/OpenAI client'],
  },
  {
    id: 'server',
    type: 'server' as const,
    title: 'HTTP Server :8080',
    subtitle: 'GoZen ServeMux',
    color: '#3b82f6',
    glowColor: 'rgba(59, 130, 246, 0.6)',
    icon: '\xF0\x9F\x8C\x90',
    details: ['10MB body limit', 'Goroutine per request', 'Context propagation'],
  },
  {
    id: 'router',
    type: 'router' as const,
    title: 'Smart Router',
    subtitle: 'getProviderChain()',
    color: '#a855f7',
    glowColor: 'rgba(168, 85, 247, 0.6)',
    icon: '\xF0\x9F\xA7\xA0',
    details: ['Format-aware priority', 'Auto-fallback chain', 'Zero IPC'],
  },
  {
    id: 'keypool',
    type: 'keypool' as const,
    title: 'Key Pool',
    subtitle: 'Round-robin + Cooldown',
    color: '#f59e0b',
    glowColor: 'rgba(245, 158, 11, 0.6)',
    icon: '\xF0\x9F\x94\x91',
    details: ['Thread-safe mutex', 'Per-key cooldown (60s)', 'Usage/failure tracking'],
  },
  {
    id: 'provider-zen',
    type: 'provider' as const,
    title: 'Provider 1: OpenCode Zen',
    subtitle: 'Anthropic format — direct',
    color: '#ff6b35',
    glowColor: 'rgba(255, 107, 53, 0.6)',
    icon: '\xE2\x9A\xA1',
    details: ['Direct passthrough', 'No translation overhead', 'Priority: 1st'],
  },
  {
    id: 'translation',
    type: 'translation' as const,
    title: 'Translation Layer',
    subtitle: 'Anthropic \u2194 OpenAI',
    color: '#a855f7',
    glowColor: 'rgba(168, 85, 247, 0.6)',
    icon: '\xF0\x9F\x94\x84',
    details: [
      'System prompt \u2192 first message',
      'Content blocks \u2192 string',
      'input_schema \u2192 parameters',
      'Model mapping via model_map',
    ],
  },
  {
    id: 'provider-go',
    type: 'provider' as const,
    title: 'Provider 2: OpenCode Go',
    subtitle: 'OpenAI format — translated',
    color: '#00d9a3',
    glowColor: 'rgba(0, 217, 163, 0.6)',
    icon: '\xE2\x9A\xA1',
    details: ['Requires translation', 'SSE stream conversion', 'Priority: 2nd'],
  },
  {
    id: 'provider-or',
    type: 'provider' as const,
    title: 'Provider 3: OpenRouter',
    subtitle: 'Free model fallback',
    color: '#00d9a3',
    glowColor: 'rgba(0, 217, 163, 0.6)',
    icon: '\xE2\x9A\xA1',
    details: ['mistral-7b:free', 'llama-3.1-8b:free', 'gemma-2-9b:free', 'Priority: 3rd (last resort)'],
  },
  {
    id: 'sse',
    type: 'sse' as const,
    title: 'SSE Stream Translation',
    subtitle: 'Real-time line-by-line',
    color: '#ffd700',
    glowColor: 'rgba(255, 215, 0, 0.6)',
    icon: '\xF0\x9F\x93\xA1',
    details: [
      'delta.content \u2192 text_delta',
      'finish_reason \u2192 stop_reason',
      '[DONE] \u2192 message_stop',
      'Flusher after every chunk',
    ],
  },
  {
    id: 'response',
    type: 'response' as const,
    title: 'Client Response',
    subtitle: 'Streaming tokens delivered',
    color: '#00ff88',
    glowColor: 'rgba(0, 255, 136, 0.6)',
    icon: '\xE2\x9C\x85',
    details: ['Client never knows translation occurred', 'Real-time token delivery'],
  },
];
EOF

# --- src/lib/utils.ts ---
cat > src/lib/utils.ts << 'EOF'
import { clsx, type ClassValue } from "clsx"
import { twMerge } from "tailwind-merge"

export function cn(...inputs: ClassValue[]) {
  return twMerge(clsx(inputs))
}
EOF

ok "src/lib/ created"

# --- src/hooks/useProxyMetrics.ts ---
cat > src/hooks/useProxyMetrics.ts << 'EOF'
'use client';

import { useState, useEffect, useCallback } from 'react';
import type { MetricsResponse, HealthResponse } from '@/lib/types';

const PROXY_BASE = process.env.NEXT_PUBLIC_PROXY_URL || 'http://localhost:8080';
const POLL_INTERVAL = 3000;

export function useProxyMetrics() {
  const [metrics, setMetrics] = useState<MetricsResponse | null>(null);
  const [health, setHealth] = useState<HealthResponse | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);

  const fetchMetrics = useCallback(async () => {
    try {
      const [metricsRes, healthRes] = await Promise.all([
        fetch(`${PROXY_BASE}/metrics`),
        fetch(`${PROXY_BASE}/health`),
      ]);

      if (metricsRes.ok) {
        setMetrics(await metricsRes.json());
      }
      if (healthRes.ok) {
        setHealth(await healthRes.json());
      }
      setError(null);
    } catch {
      setError('Proxy offline — running in demo mode');
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    fetchMetrics();
    const interval = setInterval(fetchMetrics, POLL_INTERVAL);
    return () => clearInterval(interval);
  }, [fetchMetrics]);

  return { metrics, health, error, loading, refetch: fetchMetrics };
}

export const DEMO_METRICS: MetricsResponse = {
  requests: 1247,
  successes: 1183,
  failures: 12,
  retries: 52,
  fallbacks: 23,
  uptime: '4h32m',
  providers: {
    opencode_zen: {
      format: 'anthropic',
      available: 2,
      total_keys: 2,
      keys: [
        { index: 0, uses: 642, failures: 3, cooldown: 'none', last_used: '14:32:01' },
        { index: 1, uses: 541, failures: 1, cooldown: 'none', last_used: '14:31:58' },
      ],
    },
    opencode_go: {
      format: 'openai',
      available: 1,
      total_keys: 2,
      keys: [
        { index: 0, uses: 45, failures: 2, cooldown: '23s', last_used: '14:31:35' },
        { index: 1, uses: 38, failures: 0, cooldown: 'none', last_used: '14:30:12' },
      ],
    },
    openrouter: {
      format: 'openai',
      available: 1,
      total_keys: 1,
      keys: [
        { index: 0, uses: 12, failures: 1, cooldown: 'none', last_used: '14:28:44' },
      ],
    },
  },
};
EOF

ok "src/hooks/ created"

# ============================================================
# 5. Components
# ============================================================

# --- src/components/ThreeBackground.tsx ---
cat > src/components/ThreeBackground.tsx << 'EOF'
'use client';

import { useRef, useMemo } from 'react';
import { Canvas, useFrame } from '@react-three/fiber';
import * as THREE from 'three';

function Particles() {
  const ref = useRef<THREE.Points>(null);
  const count = 800;

  const positions = useMemo(() => {
    const arr = new Float32Array(count * 3);
    for (let i = 0; i < count; i++) {
      arr[i * 3] = (Math.random() - 0.5) * 30;
      arr[i * 3 + 1] = (Math.random() - 0.5) * 30;
      arr[i * 3 + 2] = (Math.random() - 0.5) * 20;
    }
    return arr;
  }, []);

  const colors = useMemo(() => {
    const arr = new Float32Array(count * 3);
    const palette = [
      [1.0, 0.42, 0.21],
      [0.0, 0.85, 0.64],
      [0.66, 0.33, 0.97],
      [1.0, 0.84, 0.0],
    ];
    for (let i = 0; i < count; i++) {
      const c = palette[Math.floor(Math.random() * palette.length)];
      arr[i * 3] = c[0];
      arr[i * 3 + 1] = c[1];
      arr[i * 3 + 2] = c[2];
    }
    return arr;
  }, []);

  useFrame((state) => {
    if (ref.current) {
      ref.current.rotation.y = state.clock.elapsedTime * 0.03;
      ref.current.rotation.x = state.clock.elapsedTime * 0.01;
    }
  });

  return (
    <points ref={ref}>
      <bufferGeometry>
        <bufferAttribute
          attach="attributes-position"
          count={count}
          array={positions}
          itemSize={3}
        />
        <bufferAttribute
          attach="attributes-color"
          count={count}
          array={colors}
          itemSize={3}
        />
      </bufferGeometry>
      <pointsMaterial
        size={0.08}
        vertexColors
        transparent
        opacity={0.6}
        sizeAttenuation
        depthWrite={false}
        blending={THREE.AdditiveBlending}
      />
    </points>
  );
}

export default function ThreeBackground() {
  return (
    <div className="fixed inset-0 -z-10">
      <Canvas
        camera={{ position: [0, 0, 10], fov: 60 }}
        style={{ background: 'linear-gradient(180deg, #0a0a1a 0%, #1a0a2a 100%)' }}
      >
        <Particles />
        <fog attach="fog" args={['#0a0a1a', 5, 25]} />
      </Canvas>
    </div>
  );
}
EOF

# --- src/components/FlowNode.tsx ---
cat > src/components/FlowNode.tsx << 'EOF'
'use client';

import { motion } from 'framer-motion';
import { useState } from 'react';
import type { FlowNodeData } from '@/lib/types';
import { COLORS } from '@/lib/constants';

interface FlowNodeProps {
  node: FlowNodeData;
  index: number;
  isActive?: boolean;
  onTap?: () => void;
}

export default function FlowNode({ node, index, isActive, onTap }: FlowNodeProps) {
  const [expanded, setExpanded] = useState(false);

  return (
    <motion.div
      initial={{ opacity: 0, y: 40, scale: 0.8 }}
      animate={{ opacity: 1, y: 0, scale: 1 }}
      transition={{
        delay: index * 0.12,
        type: 'spring',
        stiffness: 120,
        damping: 14,
      }}
      whileTap={{ scale: 0.95 }}
      onClick={() => {
        setExpanded(!expanded);
        onTap?.();
      }}
      className="relative cursor-pointer w-full max-w-sm mx-auto"
      style={{ zIndex: expanded ? 50 : 10 }}
    >
      <motion.div
        className="absolute inset-0 rounded-2xl blur-xl"
        style={{ backgroundColor: node.glowColor }}
        animate={{
          opacity: isActive ? [0.4, 0.8, 0.4] : [0.2, 0.4, 0.2],
          scale: isActive ? [1, 1.05, 1] : [1, 1.02, 1],
        }}
        transition={{
          duration: 2,
          repeat: Infinity,
          ease: 'easeInOut',
        }}
      />

      <div
        className="relative rounded-2xl border p-4 backdrop-blur-md"
        style={{
          backgroundColor: COLORS.cardBg,
          borderColor: expanded ? node.color : COLORS.border,
          boxShadow: expanded
            ? `0 0 30px ${node.glowColor}, inset 0 0 20px rgba(0,0,0,0.3)`
            : `0 4px 20px rgba(0,0,0,0.4)`,
        }}
      >
        <div className="flex items-center gap-3">
          <motion.div
            className="flex h-12 w-12 shrink-0 items-center justify-center rounded-xl text-2xl"
            style={{
              background: `linear-gradient(135deg, ${node.color}40, ${node.color}10)`,
              border: `1px solid ${node.color}60`,
            }}
            animate={
              isActive
                ? { boxShadow: [`0 0 10px ${node.color}`, `0 0 25px ${node.color}`, `0 0 10px ${node.color}`] }
                : {}
            }
            transition={{ duration: 1.5, repeat: Infinity }}
          >
            {node.icon}
          </motion.div>
          <div className="flex-1 min-w-0">
            <h3 className="text-sm font-bold truncate" style={{ color: node.color }}>
              {node.title}
            </h3>
            <p className="text-xs text-gray-400 truncate">{node.subtitle}</p>
          </div>
        </div>

        <motion.div
          initial={false}
          animate={{ height: expanded ? 'auto' : 0, opacity: expanded ? 1 : 0 }}
          transition={{ duration: 0.3, ease: 'easeInOut' }}
          className="overflow-hidden"
        >
          {node.details && (
            <ul className="mt-3 space-y-1.5 border-t pt-3" style={{ borderColor: `${node.color}30` }}>
              {node.details.map((detail, i) => (
                <li key={i} className="flex items-start gap-2 text-xs text-gray-300">
                  <span style={{ color: node.color }}>&#9656;</span>
                  <span>{detail}</span>
                </li>
              ))}
            </ul>
          )}
        </motion.div>
      </div>
    </motion.div>
  );
}
EOF

# --- src/components/FlowConnection.tsx ---
cat > src/components/FlowConnection.tsx << 'EOF'
'use client';

import { motion } from 'framer-motion';

interface FlowConnectionProps {
  color?: string;
  active?: boolean;
  label?: string;
}

export default function FlowConnection({
  color = '#a855f7',
  active = false,
  label,
}: FlowConnectionProps) {
  return (
    <div className="relative flex flex-col items-center py-1">
      {label && (
        <span className="text-[10px] text-gray-500 mb-1 italic">{label}</span>
      )}

      <div
        className="relative h-8 w-0.5 overflow-hidden rounded-full"
        style={{ backgroundColor: `${color}20` }}
      >
        <motion.div
          className="absolute inset-x-0 h-4 rounded-full"
          style={{
            background: `linear-gradient(to bottom, transparent, ${color}, transparent)`,
          }}
          animate={{ y: ['-100%', '200%'] }}
          transition={{
            duration: 1.2,
            repeat: Infinity,
            ease: 'easeInOut',
          }}
        />
      </div>

      {active &&
        [0, 0.4, 0.8].map((delay, i) => (
          <motion.div
            key={i}
            className="absolute h-2 w-2 rounded-full"
            style={{
              backgroundColor: color,
              boxShadow: `0 0 8px ${color}`,
            }}
            initial={{ y: -10, opacity: 0 }}
            animate={{ y: 30, opacity: [0, 1, 0] }}
            transition={{
              duration: 1.5,
              repeat: Infinity,
              delay,
              ease: 'easeIn',
            }}
          />
        ))}
    </div>
  );
}
EOF

# --- src/components/MetricsPanel.tsx ---
cat > src/components/MetricsPanel.tsx << 'EOF'
'use client';

import { motion } from 'framer-motion';
import { useProxyMetrics, DEMO_METRICS } from '@/hooks/useProxyMetrics';
import { COLORS } from '@/lib/constants';

function AnimatedCounter({ value, color }: { value: number; color: string }) {
  return (
    <motion.span
      key={value}
      initial={{ scale: 1.3, color: '#ffffff' }}
      animate={{ scale: 1, color }}
      transition={{ duration: 0.4 }}
      className="text-2xl font-bold tabular-nums"
    >
      {value.toLocaleString()}
    </motion.span>
  );
}

export default function MetricsPanel() {
  const { metrics, error } = useProxyMetrics();
  const data = metrics || DEMO_METRICS;
  const successRate = data.requests > 0 ? ((data.successes / data.requests) * 100).toFixed(1) : '0';

  return (
    <motion.div
      initial={{ opacity: 0, y: 20 }}
      animate={{ opacity: 1, y: 0 }}
      className="w-full max-w-sm mx-auto space-y-3"
    >
      <div className="flex items-center justify-between rounded-xl border border-purple-500/30 bg-black/40 px-4 py-2 backdrop-blur-md">
        <span className="text-xs text-gray-400">Proxy Status</span>
        <div className="flex items-center gap-2">
          <motion.div
            className="h-2 w-2 rounded-full"
            style={{ backgroundColor: error ? COLORS.error : COLORS.success }}
            animate={{ opacity: [1, 0.3, 1] }}
            transition={{ duration: 1.5, repeat: Infinity }}
          />
          <span
            className="text-xs font-medium"
            style={{ color: error ? COLORS.error : COLORS.success }}
          >
            {error ? 'DEMO MODE' : 'ONLINE'}
          </span>
        </div>
      </div>

      <div className="grid grid-cols-2 gap-3">
        <div className="rounded-xl border border-blue-500/20 bg-black/40 p-3 backdrop-blur-md">
          <p className="text-[10px] uppercase tracking-wider text-gray-500">Requests</p>
          <AnimatedCounter value={data.requests} color="#60a5fa" />
        </div>
        <div className="rounded-xl border border-green-500/20 bg-black/40 p-3 backdrop-blur-md">
          <p className="text-[10px] uppercase tracking-wider text-gray-500">Successes</p>
          <AnimatedCounter value={data.successes} color={COLORS.success} />
        </div>
        <div className="rounded-xl border border-red-500/20 bg-black/40 p-3 backdrop-blur-md">
          <p className="text-[10px] uppercase tracking-wider text-gray-500">Failures</p>
          <AnimatedCounter value={data.failures} color={COLORS.error} />
        </div>
        <div className="rounded-xl border border-amber-500/20 bg-black/40 p-3 backdrop-blur-md">
          <p className="text-[10px] uppercase tracking-wider text-gray-500">Fallbacks</p>
          <AnimatedCounter value={data.fallbacks} color="#f59e0b" />
        </div>
      </div>

      <div className="rounded-xl border border-purple-500/20 bg-black/40 p-3 backdrop-blur-md">
        <div className="flex items-center justify-between">
          <span className="text-xs text-gray-400">Success Rate</span>
          <span className="text-lg font-bold" style={{ color: COLORS.success }}>
            {successRate}%
          </span>
        </div>
        <div className="mt-2 h-2 overflow-hidden rounded-full bg-gray-800">
          <motion.div
            className="h-full rounded-full"
            style={{ background: `linear-gradient(90deg, ${COLORS.anthropic}, ${COLORS.success})` }}
            initial={{ width: 0 }}
            animate={{ width: `${successRate}%` }}
            transition={{ duration: 1, ease: 'easeOut' }}
          />
        </div>
      </div>

      <div className="rounded-xl border border-purple-500/20 bg-black/40 p-3 backdrop-blur-md">
        <p className="mb-2 text-[10px] uppercase tracking-wider text-gray-500">Key Pool Status</p>
        <div className="space-y-2">
          {Object.entries(data.providers).map(([name, provider]) => (
            <div key={name} className="flex items-center justify-between text-xs">
              <span className="text-gray-300">{name}</span>
              <div className="flex items-center gap-2">
                <span
                  className="rounded px-1.5 py-0.5 text-[10px] font-medium"
                  style={{
                    color: provider.format === 'anthropic' ? COLORS.anthropic : COLORS.openai,
                    backgroundColor: `${provider.format === 'anthropic' ? COLORS.anthropic : COLORS.openai}20`,
                  }}
                >
                  {provider.format}
                </span>
                <span className="text-gray-400">
                  {provider.available}/{provider.total_keys} keys
                </span>
              </div>
            </div>
          ))}
        </div>
      </div>

      <div className="text-center text-xs text-gray-500">Uptime: {data.uptime}</div>

      {error && (
        <p className="text-center text-[10px] text-gray-600">
          Showing demo data. Start OmniProxy and set NEXT_PUBLIC_PROXY_URL to see live metrics.
        </p>
      )}
    </motion.div>
  );
}
EOF

# --- src/components/ProviderChainDetail.tsx ---
cat > src/components/ProviderChainDetail.tsx << 'EOF'
'use client';

import { motion } from 'framer-motion';
import { DEMO_METRICS } from '@/hooks/useProxyMetrics';
import { COLORS } from '@/lib/constants';

export default function ProviderChainDetail() {
  const data = DEMO_METRICS;

  return (
    <motion.div
      initial={{ opacity: 0, y: 20 }}
      animate={{ opacity: 1, y: 0 }}
      className="w-full max-w-sm mx-auto space-y-3"
    >
      <h3 className="text-center text-sm font-bold text-purple-400">Provider Chain Priority</h3>

      {Object.entries(data.providers).map(([name, provider], idx) => (
        <motion.div
          key={name}
          initial={{ opacity: 0, x: -20 }}
          animate={{ opacity: 1, x: 0 }}
          transition={{ delay: idx * 0.1 }}
          className="rounded-xl border bg-black/40 p-3 backdrop-blur-md"
          style={{
            borderColor: `${provider.format === 'anthropic' ? COLORS.anthropic : COLORS.openai}40`,
          }}
        >
          <div className="flex items-center justify-between">
            <div className="flex items-center gap-2">
              <span
                className="flex h-6 w-6 items-center justify-center rounded-full text-xs font-bold"
                style={{
                  backgroundColor: `${provider.format === 'anthropic' ? COLORS.anthropic : COLORS.openai}30`,
                  color: provider.format === 'anthropic' ? COLORS.anthropic : COLORS.openai,
                }}
              >
                {idx + 1}
              </span>
              <span className="text-xs font-medium text-white">{name}</span>
            </div>
            <span
              className="text-[10px]"
              style={{ color: provider.available > 0 ? COLORS.success : COLORS.error }}
            >
              {provider.available > 0 ? '\u25CF ACTIVE' : '\u25CF COOLDOWN'}
            </span>
          </div>

          <div className="mt-2 space-y-1">
            {provider.keys.map((key) => (
              <div
                key={key.index}
                className="flex items-center justify-between text-[10px] text-gray-400"
              >
                <span>Key #{key.index}</span>
                <div className="flex items-center gap-3">
                  <span>Uses: {key.uses}</span>
                  <span style={{ color: key.failures > 0 ? COLORS.error : COLORS.textDim }}>
                    Fails: {key.failures}
                  </span>
                  <span
                    className="rounded px-1 py-0.5"
                    style={{
                      backgroundColor:
                        key.cooldown === 'none' ? `${COLORS.success}20` : `${COLORS.error}20`,
                      color: key.cooldown === 'none' ? COLORS.success : COLORS.error,
                    }}
                  >
                    {key.cooldown === 'none' ? 'READY' : `CD ${key.cooldown}`}
                  </span>
                </div>
              </div>
            ))}
          </div>
        </motion.div>
      ))}

      <div className="space-y-1 text-center text-[10px] text-gray-600">
        <p>&#8595; 429 / 5xx triggers fallback</p>
        <p>&#8595; All keys exhausted &#8594; next provider</p>
        <p>&#8595; All providers exhausted &#8594; 503 error</p>
      </div>
    </motion.div>
  );
}
EOF

ok "src/components/ created"

# ============================================================
# 6. App pages
# ============================================================

# --- src/app/globals.css ---
cat > src/app/globals.css << 'CSSEOF'
@import "tailwindcss";
@import "tw-animate-css";

@custom-variant dark (&:is(.dark *));

@theme inline {
  --color-background: var(--background);
  --color-foreground: var(--foreground);
  --font-sans: var(--font-geist-sans);
  --font-mono: var(--font-geist-mono);
  --color-sidebar-ring: var(--sidebar-ring);
  --color-sidebar-border: var(--sidebar-border);
  --color-sidebar-accent-foreground: var(--sidebar-accent-foreground);
  --color-sidebar-accent: var(--sidebar-accent);
  --color-sidebar-primary-foreground: var(--sidebar-primary-foreground);
  --color-sidebar-primary: var(--sidebar-primary);
  --color-sidebar-foreground: var(--sidebar-foreground);
  --color-sidebar: var(--sidebar);
  --color-chart-5: var(--chart-5);
  --color-chart-4: var(--chart-4);
  --color-chart-3: var(--chart-3);
  --color-chart-2: var(--chart-2);
  --color-chart-1: var(--chart-1);
  --color-ring: var(--ring);
  --color-input: var(--input);
  --color-border: var(--border);
  --color-destructive: var(--destructive);
  --color-accent-foreground: var(--accent-foreground);
  --color-accent: var(--accent);
  --color-muted-foreground: var(--muted-foreground);
  --color-muted: var(--muted);
  --color-secondary-foreground: var(--secondary-foreground);
  --color-secondary: var(--secondary);
  --color-primary-foreground: var(--primary-foreground);
  --color-primary: var(--primary);
  --color-popover-foreground: var(--popover-foreground);
  --color-popover: var(--popover);
  --color-card-foreground: var(--card-foreground);
  --color-card: var(--card);
  --radius-sm: calc(var(--radius) - 4px);
  --radius-md: calc(var(--radius) - 2px);
  --radius-lg: var(--radius);
  --radius-xl: calc(var(--radius) + 4px);
}

:root {
  --radius: 0.625rem;
  --background: #0a0a1a;
  --foreground: #ffffff;
  --card: #141428;
  --card-foreground: #ffffff;
  --popover: #141428;
  --popover-foreground: #ffffff;
  --primary: #a855f7;
  --primary-foreground: #ffffff;
  --secondary: #1e1e3a;
  --secondary-foreground: #ffffff;
  --muted: #1e1e3a;
  --muted-foreground: #a0a0c0;
  --accent: #1e1e3a;
  --accent-foreground: #ffffff;
  --destructive: #ff3366;
  --border: rgba(168, 85, 247, 0.3);
  --input: rgba(168, 85, 247, 0.2);
  --ring: #a855f7;
  --chart-1: #ff6b35;
  --chart-2: #00d9a3;
  --chart-3: #a855f7;
  --chart-4: #ffd700;
  --chart-5: #00ff88;
}

@layer base {
  * {
    @apply border-border outline-ring/50;
  }
  body {
    @apply bg-background text-foreground;
  }
}

::-webkit-scrollbar {
  width: 6px;
}

::-webkit-scrollbar-track {
  background: transparent;
}

::-webkit-scrollbar-thumb {
  background: rgba(168, 85, 247, 0.3);
  border-radius: 3px;
}

::-webkit-scrollbar-thumb:hover {
  background: rgba(168, 85, 247, 0.5);
}
CSSEOF

# --- src/app/layout.tsx ---
cat > src/app/layout.tsx << 'EOF'
import type { Metadata, Viewport } from 'next';
import { Geist, Geist_Mono } from 'next/font/google';
import './globals.css';

const geistSans = Geist({
  variable: '--font-geist-sans',
  subsets: ['latin'],
});

const geistMono = Geist_Mono({
  variable: '--font-geist-mono',
  subsets: ['latin'],
});

export const metadata: Metadata = {
  title: 'OmniProxy v2.0 \u2014 Hermes System Flowchart',
  description:
    'Interactive infographic-motion flowchart for the OmniProxy unified smart router',
};

export const viewport: Viewport = {
  width: 'device-width',
  initialScale: 1,
  maximumScale: 1,
  userScalable: false,
  themeColor: '#0a0a1a',
};

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html lang="en" className="dark" suppressHydrationWarning>
      <body
        className={`${geistSans.variable} ${geistMono.variable} min-h-screen bg-[#0a0a1a] text-white antialiased`}
      >
        {children}
      </body>
    </html>
  );
}
EOF

# --- src/app/page.tsx ---
cat > src/app/page.tsx << 'EOF'
'use client';

import { useState, useEffect } from 'react';
import { motion, AnimatePresence } from 'framer-motion';
import dynamic from 'next/dynamic';
import FlowNode from '@/components/FlowNode';
import FlowConnection from '@/components/FlowConnection';
import MetricsPanel from '@/components/MetricsPanel';
import ProviderChainDetail from '@/components/ProviderChainDetail';
import { FLOW_NODES, COLORS } from '@/lib/constants';

const ThreeBackground = dynamic(() => import('@/components/ThreeBackground'), {
  ssr: false,
  loading: () => (
    <div
      className="fixed inset-0 -z-10"
      style={{ background: 'linear-gradient(180deg, #0a0a1a 0%, #1a0a2a 100%)' }}
    />
  ),
});

type TabId = 'flowchart' | 'metrics' | 'providers';

const TABS: { id: TabId; label: string; icon: string }[] = [
  { id: 'flowchart', label: 'Flow', icon: '\uD83C\uDF0A' },
  { id: 'metrics', label: 'Metrics', icon: '\uD83D\uDCCA' },
  { id: 'providers', label: 'Providers', icon: '\uD83D\uDD17' },
];

const AUDIT_FIXES = [
  'GOMAXPROCS fixed',
  'Pre-response retry',
  'Bidirectional translation',
  'SSE streaming',
  'Flush per chunk',
  'Config external',
  '10MB body limit',
  'Graceful shutdown',
  '/health + /metrics',
  'Error passthrough',
  'Context propagation',
];

function getConnectionLabel(nodeId: string): string | undefined {
  if (nodeId === 'provider-zen') return 'if 429 \u2192 fallback';
  if (nodeId === 'provider-go') return 'if exhausted \u2192 fallback';
  if (nodeId === 'translation') return 'only for OpenAI format';
  return undefined;
}

export default function Home() {
  const [activeTab, setActiveTab] = useState<TabId>('flowchart');
  const [activeNode, setActiveNode] = useState<string | null>(null);
  const [mounted, setMounted] = useState(false);

  useEffect(() => {
    setMounted(true);
  }, []);

  if (!mounted) {
    return (
      <div
        className="min-h-screen w-full"
        style={{ background: 'linear-gradient(180deg, #0a0a1a 0%, #1a0a2a 100%)' }}
      />
    );
  }

  return (
    <main className="relative min-h-screen w-full overflow-x-hidden pb-20">
      <ThreeBackground />

      <motion.header
        initial={{ opacity: 0, y: -20 }}
        animate={{ opacity: 1, y: 0 }}
        className="sticky top-0 z-40 border-b border-purple-500/20 bg-black/60 backdrop-blur-lg"
      >
        <div className="mx-auto max-w-md px-4 py-3">
          <div className="flex items-center justify-between">
            <div>
              <h1 className="text-lg font-bold" style={{ color: COLORS.translation }}>
                OmniProxy v2.0
              </h1>
              <p className="text-[10px] text-gray-500">
                Unified Smart Router &middot; Hermes System
              </p>
            </div>
            <motion.div
              className="rounded-full border border-green-500/30 px-2 py-0.5 text-[10px]"
              style={{ color: COLORS.success }}
              animate={{ opacity: [1, 0.5, 1] }}
              transition={{ duration: 2, repeat: Infinity }}
            >
              100% FREE
            </motion.div>
          </div>

          <div className="mt-3 flex gap-1 rounded-xl bg-black/40 p-1">
            {TABS.map((tab) => (
              <button
                key={tab.id}
                onClick={() => setActiveTab(tab.id)}
                className="relative flex-1 rounded-lg py-2 text-xs font-medium transition-colors"
                style={{
                  color: activeTab === tab.id ? '#ffffff' : '#6b7280',
                }}
              >
                {activeTab === tab.id && (
                  <motion.div
                    layoutId="activeTab"
                    className="absolute inset-0 rounded-lg"
                    style={{
                      background: `linear-gradient(135deg, ${COLORS.translation}40, ${COLORS.anthropic}20)`,
                      border: `1px solid ${COLORS.translation}50`,
                    }}
                  />
                )}
                <span className="relative z-10">
                  {tab.icon} {tab.label}
                </span>
              </button>
            ))}
          </div>
        </div>
      </motion.header>

      <div className="mx-auto max-w-md px-4 py-6">
        <AnimatePresence mode="wait">
          {activeTab === 'flowchart' && (
            <motion.div
              key="flowchart"
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0 }}
              className="space-y-0"
            >
              {FLOW_NODES.map((node, index) => (
                <div key={node.id}>
                  <FlowNode
                    node={node}
                    index={index}
                    isActive={activeNode === node.id}
                    onTap={() => setActiveNode(activeNode === node.id ? null : node.id)}
                  />
                  {index < FLOW_NODES.length - 1 && (
                    <FlowConnection
                      color={node.color}
                      active={true}
                      label={getConnectionLabel(node.id)}
                    />
                  )}
                </div>
              ))}

              <motion.div
                initial={{ opacity: 0 }}
                animate={{ opacity: 1 }}
                transition={{ delay: 1.5 }}
                className="mt-8 rounded-xl border border-purple-500/20 bg-black/40 p-4 backdrop-blur-md"
              >
                <h3 className="mb-2 text-xs font-bold text-purple-400">Architecture: 3 Mergers</h3>
                <div className="space-y-2 text-[11px] text-gray-400">
                  <p>
                    <span style={{ color: COLORS.anthropic }}>Merge 1:</span> GoZen +
                    ExtremeRouter &mdash; single Go binary, zero IPC, ~15-25MB RAM
                  </p>
                  <p>
                    <span style={{ color: COLORS.translation }}>Merge 2:</span> Zen-Proxy &mdash;
                    invisible format translation with real-time SSE streaming
                  </p>
                  <p>
                    <span style={{ color: COLORS.openai }}>Merge 3:</span> CLIProxyAPIPlus &mdash;
                    in-memory key pool, round-robin, per-key cooldown
                  </p>
                </div>
              </motion.div>

              <motion.div
                initial={{ opacity: 0 }}
                animate={{ opacity: 1 }}
                transition={{ delay: 1.8 }}
                className="mt-3 flex flex-wrap gap-2"
              >
                {AUDIT_FIXES.map((fix) => (
                  <span
                    key={fix}
                    className="rounded-full border border-green-500/20 bg-green-500/10 px-2 py-0.5 text-[9px] text-green-400"
                  >
                    &#10003; {fix}
                  </span>
                ))}
              </motion.div>
            </motion.div>
          )}

          {activeTab === 'metrics' && (
            <motion.div
              key="metrics"
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0 }}
            >
              <MetricsPanel />
            </motion.div>
          )}

          {activeTab === 'providers' && (
            <motion.div
              key="providers"
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0 }}
            >
              <ProviderChainDetail />
            </motion.div>
          )}
        </AnimatePresence>
      </div>

      <footer className="fixed bottom-0 left-0 right-0 z-30 border-t border-purple-500/20 bg-black/60 backdrop-blur-lg">
        <div className="mx-auto max-w-md px-4 py-2 text-center text-[10px] text-gray-600">
          OmniProxy v2.0 &middot; GoZen + ExtremeRouter + CLIProxyAPIPlus + Zen-Proxy &middot;
          i5-6200U 2C/4T &middot; 8GB RAM
        </div>
      </footer>
    </main>
  );
}
EOF

ok "src/app/ created"

# ============================================================
# 7. Public assets (minimal)
# ============================================================
cat > public/robots.txt << 'EOF'
User-agent: *
Allow: /
EOF

# Minimal SVG favicon
printf '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32"><circle cx="16" cy="16" r="14" fill="#a855f7"/><text x="16" y="22" text-anchor="middle" font-size="16" fill="white" font-family="sans-serif">O</text></svg>' > public/favicon.svg

ok "public/ created"

# ============================================================
# 8. Create tarball
# ============================================================
info "Creating tarball..."
cd "$WORKTREE"
tar czf "$OUTPUT" "omniproxy-v2"

SIZE=$(du -sh "$OUTPUT" | cut -f1)
echo ""
echo -e "${GREEN}============================================================${NC}"
echo -e "${GREEN}  Installer tarball created!${NC}"
echo -e "${GREEN}============================================================${NC}"
echo -e "  ${CYAN}File:${NC}     ${OUTPUT}"
echo -e "  ${CYAN}Size:${NC}     ${SIZE}"
echo -e "  ${CYAN}Contents:${NC} omniproxy-v2/"
echo ""
echo "  Usage on target Ubuntu machine:"
echo "    tar xzf omniproxy-v2-installer.tar.gz"
echo "    cd omniproxy-v2"
echo "    sudo bash install.sh"
echo ""
echo -e "  ${YELLOW}Optional env vars:${NC}"
echo "    OMNIPROXY_PORT=3000       (default: 3000)"
echo "    NEXT_PUBLIC_PROXY_URL=... (Go proxy URL for live metrics)"
echo ""

# Cleanup worktree
rm -rf "$WORKTREE"