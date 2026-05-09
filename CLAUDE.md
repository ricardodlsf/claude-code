# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What This Repository Is

This is an archive of the **leaked source code** of Anthropic's Claude Code CLI (leaked 2026-03-31). The `src/` directory is the original unmodified source and **should not be modified**. Contributions are scoped to documentation (`docs/`), the MCP explorer server (`mcp-server/`), and the web UI (`web/`).

## Commands

### Root (Bun — for linting/typechecking the leaked `src/`)

```bash
bun install                  # Install dependencies
bun run typecheck            # TypeScript type check (tsc --noEmit)
bun run lint                 # Biome lint check
bun run lint:fix             # Biome lint with auto-fix
bun run format               # Biome format with auto-fix
bun run check                # Biome lint + TypeScript typecheck together
bun run build                # Bundle the CLI
bun run build:prod           # Bundle with minification
```

### MCP Explorer Server (`mcp-server/` — Node.js / npm)

```bash
cd mcp-server
npm install
npm run dev      # Run with tsx (no build step needed)
npm run build    # Compile TypeScript → dist/
npm start        # Run compiled dist/index.js
```

### Web UI (`web/` — Next.js / npm)

```bash
cd web
npm install
npm run dev        # Start dev server on port 3000
npm run build      # Production build
npm run lint       # ESLint
npm run type-check # TypeScript check
```

## Architecture

Claude Code is a terminal-native AI coding assistant. The core data flow is:

```
User Input → CLI Parser (Commander.js) → Query Engine → Anthropic API → Tool Execution Loop → React/Ink Terminal UI
```

### Key Files in `src/`

| File | Purpose |
|------|---------|
| `main.tsx` | CLI entrypoint — Commander.js parser, fires parallel prefetches (MDM, Keychain, API preconnect) before module evaluation, then hands off to `replLauncher.tsx` |
| `QueryEngine.ts` (~46K lines) | Core LLM engine — streaming, tool-call loops, thinking mode, retries, token counting, context window management |
| `Tool.ts` (~29K lines) | Base types and interfaces for all tools — input schemas, permission model, progress state |
| `commands.ts` (~25K lines) | Command registration and execution; uses conditional per-environment imports |
| `tools.ts` | Tool registry — where all tools are registered for the Query Engine |
| `context.ts` | Collects OS, shell, git, and user context for prompt construction |
| `replLauncher.tsx` | Launches and manages the REPL session |

### Tool Anatomy

Every tool lives in `src/tools/{ToolName}/` with a consistent structure:

```
src/tools/BashTool/
├── BashTool.ts   ← Core execution logic, Zod input schema, permission declarations
├── UI.tsx        ← How invocation and results render in the terminal (Ink components)
└── prompt.ts     ← What the system prompt says about this tool
```

Tools declare `isConcurrencySafe()` to indicate whether they can run in parallel with other tools.

### Command Anatomy

Commands live in `src/commands/` as either a directory or `.ts` file. Three types:

- **PromptCommand** — Sends a formatted prompt to the LLM with injected tools (e.g. `/review`, `/commit`)
- **LocalCommand** — Runs in-process, returns plain text (e.g. `/cost`, `/version`)
- **LocalJSXCommand** — Runs in-process, returns React JSX (e.g. `/doctor`)

### Key Subsystems

| Directory | Purpose |
|-----------|---------|
| `src/entrypoints/` | CLI session orchestration (`cli.tsx`), MCP server mode (`mcp.ts`), Agent SDK (`sdk/`) |
| `src/bridge/` | IDE integration (VS Code, JetBrains) — bidirectional messaging over JWT-authenticated sessions; gated behind `BRIDGE_MODE` feature flag |
| `src/coordinator/` | Multi-agent orchestration for agent swarms |
| `src/services/` | External integrations: Anthropic API, MCP client, OAuth, LSP, GrowthBook analytics, plugins, context compaction |
| `src/hooks/toolPermission/` | Per-tool permission checks invoked on every tool call |
| `src/state/AppStateStore.ts` | Global mutable state — passed into tool contexts for access to conversation history and settings |
| `src/schemas/` | Zod v4 schemas for all config (user settings, project settings, org policies, permission rules) |
| `src/migrations/` | Config format migrations between versions |
| `src/skills/` | Reusable workflow definitions executed via `SkillTool` |
| `src/plugins/` | Plugin loader and built-in plugins |
| `src/tasks/` | Task management system |
| `src/memdir/` | Persistent memory directory |

### Feature Flags (Dead Code Elimination)

Bun's bundler strips inactive feature flags entirely at build time:

```typescript
import { feature } from 'bun:bundle'

if (feature('VOICE_MODE')) {
  // This code is removed from non-voice builds
}
```

In **development** (unbundled), `scripts/bun-plugin-shims.ts` is preloaded (see `bunfig.toml`) to redirect `bun:bundle` imports to `src/shims/bun-bundle.ts`, which returns `false` for all flags so the code runs safely without bundling.

Notable flags: `PROACTIVE`, `KAIROS`, `BRIDGE_MODE`, `DAEMON`, `VOICE_MODE`, `AGENT_TRIGGERS`, `MONITOR_TOOL`, `COORDINATOR_MODE`, `WORKFLOW_SCRIPTS`.

### Startup Optimization Pattern

`main.tsx` fires parallel side-effect prefetches (`startMdmRawRead()`, `startKeychainPrefetch()`) before expensive module imports to minimize startup latency. Heavy modules (OpenTelemetry ~400KB, gRPC ~700KB) are deferred via dynamic `import()`.

## Code Style (for `mcp-server/`, `web/`, `docs/`, tooling)

The original `src/` uses these conventions — match them for any new tooling:

- **Linter**: Biome (not ESLint) — run `bun run lint:fix` to auto-fix
- **Indentation**: tabs (width 2) in TypeScript/JavaScript; spaces in JSON
- **Quotes**: single quotes in JS/TS
- **Semicolons**: omitted (ASI)
- **Line width**: 100 characters
- **Imports**: ESM with explicit `.js` extensions (e.g. `from './commands.js'`)
- **Naming**: `PascalCase` for classes/components, `camelCase` for functions, `UPPER_SNAKE_CASE` for constants, kebab-case for files/directories
- **Exports**: features export through `index.ts` files
- **Ant-only code**: some paths are gated on `process.env.USER_TYPE === 'ant'` (Anthropic-internal)

## MCP Explorer Server

`mcp-server/` is a standalone Node.js package published as `claude-code-explorer-mcp` on npm. It exposes tools for browsing the `src/` tree via any MCP-compatible client. The `CLAUDE_CODE_SRC_ROOT` env var overrides the source root path (defaults to the sibling `src/` directory).
