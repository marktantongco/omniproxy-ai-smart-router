# OmniProxy v2.0 — Companion Skills

OmniProxy is a pure router. These companion skills extend your opencode
workflow without bundling into OmniProxy itself.

## Discover skills

OmniProxy's plugins are discoverable via the [skills.sh](https://skills.sh)
ecosystem:

```bash
# Find OmniProxy-related skills
npx skills find omniproxy

# Install the OmniProxy plugin
npx skills add opencode-plugin-omniproxy

# Install the quota sidebar
npx skills add opencode-plugin-omniproxy-quota
```

The `npx skills` CLI is the package manager for the open agent skills
ecosystem. Browse all skills at <https://skills.sh>.

## Recommended companion: browser-search

For web research inside opencode, install
[`Johell1NS/browser-search`](https://github.com/Johell1NS/browser-search):

```bash
npx skills add Johell1NS/browser-search
```

**What it provides:**
- SearXNG metasearch (self-hosted, free, unlimited)
- Camofox browser for standard browsing
- CloakBrowser for anti-bot-protected sites
- Three-tier escalation: SearXNG → Camofox → CloakBrowser
- Anti-hallucination by design (search first, answer second)

**Why it pairs with OmniProxy:**
OmniProxy handles LLM routing. browser-search handles web research. They
operate at different layers and compose cleanly:

```
opencode agent
  ├─ OmniProxy plugin → routes LLM requests (Zen/Go/OpenRouter)
  └─ browser-search skill → fetches web content for the agent
```

**Install dependencies:**

```bash
# Inside the browser-search skill directory
npm install
node -e "import('cloakbrowser').then(c => c.ensureBinary())"
bash scripts/check.sh
```

Requires Docker for SearXNG + Camofox.

## Skill directory layout

OmniProxy's installer tarball includes a `skills/` directory with
pre-configured skill stubs. To use:

```bash
tar xzf omniproxy-v2-omarchy-installer.tar.gz
cd omniproxy-v2-omarchy
cp -r skills/browser-search ~/.opencode/skills/
```

opencode v2 discovers skills from `~/.opencode/skills/` automatically.

## Other useful skills

Browse <https://skills.sh/trending> for more. Notable entries:

| Skill | Description |
| --- | --- |
| `vercel-labs/agent-skills` | React, Next.js, web design |
| `anthropics/skills` | Frontend design, document processing |
| `mattpocock/skills` | Domain modeling, code review |
| `vercel-labs/agent-browser` | Headless browser automation |

Install any of them with `npx skills add <owner>/<repo>`.
