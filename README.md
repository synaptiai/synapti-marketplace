# Synapti Plugin Marketplace

> Agentic harnesses for Claude Code — specialized AI agents for complex analytical tasks

[![License: Apache 2.0](https://img.shields.io/badge/License-Apache_2.0-blue.svg)](LICENSE)
[![Claude Code](https://img.shields.io/badge/Claude%20Code-Plugin-orange.svg)](https://claude.com/claude-code)
[![Plugins](https://img.shields.io/badge/Plugins-9-green.svg)](#available-plugins)

## About the Marketplace

The **Synapti Plugin Marketplace** is a curated collection of Claude Code plugins designed for advanced analytical and research tasks. Each plugin provides specialized agents, skills, and commands that extend Claude Code's capabilities in specific domains.

### How to Use

1. Add the marketplace: `claude plugin marketplace add synaptiai/synapti-marketplace`
2. Browse the [Available Plugins](#available-plugins) below
3. Install using `claude plugin install <plugin-name>`
4. Use plugin commands with the `/plugin:command` syntax

---

## Available Plugins

| Plugin | Category | Description | Version |
|--------|----------|-------------|---------|
| [Agent Capability Standard ↗](https://github.com/synaptiai/agent-capability-standard) | Standards, Agent Development | Technical specification for AI agents with structural reliability. 36 atomic capabilities across 9 layers with reference workflows and safety-by-construction patterns. | 3.0.0 |
| [AI-First Org Design Kit](./plugins/ai-first-org-design-kit/) | Organizational Design | Fourteen opinionated skills for designing, deploying, adopting, and evolving AI-first organizations — diagnose coordination overhead, encode organizational identity, write specifications, convert approvals to quality gates, validate gates against hidden holdout scenarios, architect governance, redesign roles, navigate politics, operationalize, run evolution audits, generate agent configs, build maturity matrices, design adoption sprints, and write human-facing AI usage policies. | 1.5.1 |
| [Context Ledger](./plugins/context-ledger/) | Product Development | Evidence-based product development with traceable decisions, explicit trade-offs, and constrained spec generation. | 1.0.0 |
| [Decipon](./plugins/decipon/) | Content Analysis, Deep Research | Detects manipulation, propaganda, and disinformation patterns using the NCI Protocol. Analyzes content across 20 indicators with fact-checking capabilities. | 1.5.0 |
| [Dossier](./plugins/dossier/) | Documentation | Evidence-first project documentation: builds a 23-file audit-ready package where every claim carries a state and a citation, verifies it by falsification, and refuses to certify a package it cannot ground. Includes post-merge CI that refreshes affected documents after a PR merges. | 1.2.2 |
| [Flow](./plugins/flow/) | Workflow, Automation | Skill-driven workflow plugin for GitHub development with excellence-by-default quality gates. Composable skills, safety hooks, agent teams, LSP code intelligence, holdout validation, and learning loop. | 3.12.0 |
| [gh-workflow](./plugins/gh-workflow/) | Workflow, Automation | Generic GitHub workflow commands for issue management, PR creation, code review, and releases. Works with any repository by auto-detecting settings. | 1.9.1 |
| [Lead Scorer Outreach ↗](https://github.com/nymphar-ai/lead-scorer-plugin/tree/466f8005185bf2b3d2c2374ed349e2d2b78a9020/plugins/lead-scorer-outreach) | Marketing, Sales | Run B2B marketing and sales from Claude Code. The 32 skills and OAuth-connected MCP support market monitoring, approved LinkedIn scheduling, prospect qualification, outreach drafts, and opportunity tracking. | 1.0.26 |
| [Prompt Decorators ↗](https://github.com/synaptiai/prompt-decorators/tree/main/claude-code-plugin) | Prompt Engineering | Enhance prompts automatically with composable decorators (143 across 14 categories — reasoning, structure, tone, verification, and eight developer categories). Inline `::Name`/`+++Name` syntax, always-on config, and an opt-in Haiku-powered auto-selector that picks 0-3 decorators per prompt. | 0.1.1 |
| [Thanos](./plugins/thanos/) | Code Review, Architecture | Read-only simplicity reviewer for code diffs, design documents and architecture: lists what can be removed, merged or simplified, each with a simpler alternative. `/thanos:snap` reviews, `/thanos:rethink` redesigns a subsystem from its essence. | 0.1.0 |

### When to Use Each Plugin

| I want to... | Use |
|--------------|-----|
| Diagnose where organizational time goes (coordination vs. execution) | [AI-First Org Design Kit](#featured-ai-first-org-design-kit) |
| Encode organizational identity for AI agents | [AI-First Org Design Kit](#featured-ai-first-org-design-kit) |
| Convert approval chains into automated quality gates | [AI-First Org Design Kit](#featured-ai-first-org-design-kit) |
| Design governance ecosystems for agentic operations | [AI-First Org Design Kit](#featured-ai-first-org-design-kit) |
| Navigate political resistance to AI transformation | [AI-First Org Design Kit](#featured-ai-first-org-design-kit) |
| Make org design artifacts work with actual agents | [AI-First Org Design Kit](#featured-ai-first-org-design-kit) |
| Run post-deployment evolution audits on organizational design | [AI-First Org Design Kit](#featured-ai-first-org-design-kit) |
| Generate agent system prompts from role definitions | [AI-First Org Design Kit](#featured-ai-first-org-design-kit) |
| Measure AI adoption across teams with a maturity matrix | [AI-First Org Design Kit](#featured-ai-first-org-design-kit) |
| Design adoption sprints or hackathons | [AI-First Org Design Kit](#featured-ai-first-org-design-kit) |
| Write human-facing AI usage policies with risk reasoning | [AI-First Org Design Kit](#featured-ai-first-org-design-kit) |
| Export organizational design as a single reference document | [AI-First Org Design Kit](#featured-ai-first-org-design-kit) |
| Design agents with formal capability contracts | [Agent Capability Standard](#featured-agent-capability-standard) |
| Validate agent workflows for completeness | [Agent Capability Standard](#featured-agent-capability-standard) |
| Ensure safety-by-construction patterns in agents | [Agent Capability Standard](#featured-agent-capability-standard) |
| Build a product with evidence-backed decisions | [Context Ledger](#featured-context-ledger) `/ledger-full` |
| Research all aspects of a product idea in parallel | [Context Ledger](#featured-context-ledger) `/ledger-research` |
| Make explicit decisions with documented trade-offs | [Context Ledger](#featured-context-ledger) `/ledger-decide` |
| Generate PRDs where every section traces to evidence | [Context Ledger](#featured-context-ledger) `/ledger-spec` |
| Analyze articles, social media posts, or news for manipulation | [Decipon](#featured-decipon) `/decipon:analyze` |
| Quickly triage content before deeper analysis | [Decipon](#featured-decipon) `/decipon:score` |
| Research a complex topic with verified sources | [Decipon](#featured-decipon) `/decipon:deep-research` |
| Fact-check claims in content | [Decipon](#featured-decipon) `/decipon:verify` |
| Document a project so every claim cites its evidence | [Dossier](#featured-dossier) `/dossier:baseline` |
| Verify existing documentation by trying to falsify it | [Dossier](#featured-dossier) `/dossier:audit` |
| Check whether a public claim is supported before publishing it | [Dossier](#featured-dossier) `/dossier:claim` |
| Refresh documentation automatically after a PR merges | [Dossier](#featured-dossier) `/dossier:setup` |
| Start implementing a GitHub issue (autonomous, with learning) | [Flow](#featured-flow) `/flow start` |
| Create PRs with parallel review agents | [Flow](#featured-flow) `/flow pr` |
| Debug with structured root cause analysis | [Flow](#featured-flow) `/flow debug` |
| Brainstorm approaches before implementing | [Flow](#featured-flow) `/flow brainstorm` |
| Design architecture with C4 model thinking | [Flow](#featured-flow) `/flow design` |
| Check my workflow status (issues, PRs, reviews) | [gh-workflow](#featured-gh-workflow) `/gh-workflow:gh-status` |
| Create well-structured GitHub issues | [gh-workflow](#featured-gh-workflow) `/gh-workflow:gh-issue` |
| Start implementing a GitHub issue | [gh-workflow](#featured-gh-workflow) `/gh-workflow:gh-start` |
| Commit changes with context-aware classification | [gh-workflow](#featured-gh-workflow) `/gh-workflow:gh-commit` |
| Create a PR with full review and reviewer suggestions | [gh-workflow](#featured-gh-workflow) `/gh-workflow:gh-pr` |
| Review a pull request systematically | [gh-workflow](#featured-gh-workflow) `/gh-workflow:gh-review` |
| Create releases with changelogs | [gh-workflow](#featured-gh-workflow) `/gh-workflow:gh-release` |
| Review a branch, diff or design doc for what could be removed or simplified | [Thanos](#featured-thanos) `/thanos:snap` |
| Rethink a subsystem as the smallest version that delivers its essence | [Thanos](#featured-thanos) `/thanos:rethink` |
| Enhance every prompt with reasoning or structure decorators automatically | [Prompt Decorators ↗](https://github.com/synaptiai/prompt-decorators/tree/main/claude-code-plugin) `/decorate always add <Name>` |
| Inline a one-off behavior tweak (`::Concise`, `::StepByStep`, `::TreeOfThought`) | [Prompt Decorators ↗](https://github.com/synaptiai/prompt-decorators/tree/main/claude-code-plugin) `::Name` sigil |
| Let a fast model pick the right decorators per prompt for me | [Prompt Decorators ↗](https://github.com/synaptiai/prompt-decorators/tree/main/claude-code-plugin) `/decorate auto on` |
| Browse or preview the 143-decorator catalogue | [Prompt Decorators ↗](https://github.com/synaptiai/prompt-decorators/tree/main/claude-code-plugin) `/decorate list` / `preview` |

---

## Claude Desktop Compatibility

Skills from this marketplace are also available for **Claude Desktop** users. Desktop-compatible skill packages are attached to each [GitHub Release](https://github.com/synaptiai/synapti-marketplace/releases).

### What's Different?

| Feature | Claude Code | Claude Desktop |
|---------|-------------|----------------|
| Installation | `claude plugin install` | Upload ZIP in Settings |
| Commands | Full `/plugin:command` syntax | Skills only |
| Agents | Supported | Not supported |
| Frontmatter | All fields | `name`, `description` only |

### How to Install Desktop Skills

1. Go to the [Releases page](https://github.com/synaptiai/synapti-marketplace/releases)
2. Download the `.zip` file for the skill you want (e.g., `decipon--deep-research.zip`)
3. Open Claude Desktop → Settings → Skills
4. Upload the ZIP file

### Available Desktop Skills

Every skill of every plugin kept in this repository is packaged, one ZIP per skill, named `<plugin>--<skill>.zip`:

| Plugin | Skills packaged |
|--------|-----------------|
| AI-First Org Design Kit | 15 (the 14 skills and the router) |
| Context Ledger | 5 |
| Decipon | 2 (`deep-research`, `nci-analysis`) |
| Dossier | 10 |
| Flow | 32 |
| gh-workflow | 7 |
| Thanos | 1 (`thanos-doctrine`) |

Agent Capability Standard, Lead Scorer Outreach, and Prompt Decorators are maintained and distributed from their own repositories.

> **Note**: Desktop packages are automatically generated during releases. They contain the same skill content with Claude Code-specific frontmatter fields (`context`, `agent`, `hooks`, etc.) removed for compatibility.

---

## Featured: AI-First Org Design Kit

**AI-First Org Design Kit** provides fourteen opinionated skills that guide founders and leaders through designing, deploying, adopting, and evolving organizations where agents handle coordination and execution while humans own specification and judgment.

### Key Insight

> Every organizational structure is a fossil — a response to constraints (scarce expertise, finite attention, expensive execution) that AI has fundamentally altered. Organizations are specification machines that pretended to be execution machines. The value was always in defining *what should exist*. AI just proved it.

### What Makes It Different

| Feature | Benefit |
|---------|---------|
| **Opinionated Personas** | Each skill has a distinct specialist persona — not generic assistants but diagnosticians, architects, and strategists |
| **One Question at a Time** | Sequential questioning produces specification-grade depth; batch questions produce shallow answers |
| **Artifact Handoff** | Skills save outputs to `$HOME/.ai-first-kit/projects/{slug}/` and auto-discover upstream artifacts |
| **Four Pathways** | Greenfield (founders), brownfield (leaders), already-deployed (evolution), and driving-adoption (maturity + sprints) paths |
| **Political Realism** | The political navigator addresses why 70% of transformations fail — people, not technology |

### Skills

| Skill | Specialist | What It Does |
|-------|-----------|-------------|
| `coordination-audit` | Organizational Diagnostician | Diagnose where time goes — specification vs. coordination vs. execution |
| `org-genome-builder` | Org Psychologist + Systems Architect | Encode values as decision rules, quality standards, communication norms |
| `specification-writer` | Specification Engineer | Create specs precise enough for autonomous agent execution |
| `quality-gate-designer` | Validation Architect | Convert approval chains into criteria-based quality gates |
| `holdout-evaluator` | Quality Gate Judge | Validate agent work against hidden holdout scenarios with an LLM judge, and record gate telemetry |
| `governance-architect` | Governance Systems Designer | Design boundaries, escalation, policy generation, decision ledger, learning loops |
| `role-value-mapper` | Team Architect | Design roles from value flows and specification responsibility |
| `political-navigator` | Power Dynamics Strategist | Map power structures, classify resistance, sequence change |
| `operationalize` | Operational Bridge | Distill all design artifacts into an agent primer (AGENT-PRIMER.md) and optionally merge governance into CLAUDE.md |
| `evolution-auditor` | Organizational Fitness Auditor | Run the learning loop post-deployment: gate effectiveness, genome fitness, authority calibration, decision ledger |
| `agent-builder` | Agent Configuration Engineer | Generate role-specific agent system prompts, tool permissions, and framework configs from organizational design artifacts |
| `maturity-ladder` | Adoption Diagnostician | Build per-role human AI maturity matrix using job titles or solo-founder operational modes, with barrier-informed progression paths and visibility infrastructure |
| `adoption-sprint-designer` | Sprint Architect | Design structured adoption sprints with barrier-informed objectives, buddy pairing, flexible scheduling, demo format, and activity-based measurement |
| `usage-policy-writer` | AI Policy Architect | Generate human-facing AI usage policy with approved tools, data classification, risk model reasoning, and exceptions |

### Installation

```bash
# Add the marketplace (one-time setup)
claude plugin marketplace add synaptiai/synapti-marketplace

# Install the plugin
claude plugin install ai-first-org-design-kit
```

### The Organizational Design Process

**Greenfield** (new orgs): `org-genome-builder → specification-writer → governance-architect → quality-gate-designer → role-value-mapper → operationalize → [optional] maturity-ladder → adoption-sprint-designer → agent-builder → [ongoing] evolution-auditor`

**Brownfield** (existing orgs): `coordination-audit → political-navigator → org-genome-builder → quality-gate-designer → specification-writer → role-value-mapper → governance-architect → operationalize → [optional] maturity-ladder → adoption-sprint-designer → usage-policy-writer → agent-builder → [ongoing] evolution-auditor`

**Already Deployed** (post-deployment): `holdout-evaluator → evolution-auditor → (revision skills based on findings) → operationalize → agent-builder`

**Driving Adoption**: `maturity-ladder → adoption-sprint-designer → usage-policy-writer → [ongoing] evolution-auditor`

The brownfield path runs `political-navigator` early — before technical redesign, not after. 70% of transformations fail because of people, not technology.

**[Full AI-First Org Design Kit Documentation →](./plugins/ai-first-org-design-kit/README.md)**

---

## Featured: Context Ledger

**Context Ledger** provides evidence-based product development — from initial research through implementation planning — where every requirement traces back to explicit decisions and documented evidence.

### Why Context Ledger?

Traditional product development starts with vibes and ends with specs that nobody trusts:
- **Specs drift from reality** — PRDs reference decisions that were never formally made
- **Assumptions hide in prose** — Trade-offs buried in paragraph 47 of a 200-page doc
- **Evidence disappears** — "Studies show..." but which studies? From when?

### Key Insight

> If you can't trace every spec requirement back to evidence and an explicit decision, you're shipping guesswork. Context Ledger enforces traceability at every stage.

### What Makes It Different

| Feature | Benefit |
|---------|---------|
| **Evidence Objects** | Atomic, traceable research with confidence scores and assumptions |
| **Decision Ledger** | Every decision documents alternatives, wins, loses, and risks created |
| **Constrained Specs** | PRDs cannot exist without DEC-* references — no vibes allowed |
| **Quality Gates** | Pipeline won't proceed until evidence and decision minimums are met |
| **Impact Reports** | Updates show exactly what downstream artifacts need regeneration |

### Commands

| Command | What It Does |
|---------|-------------|
| `/ledger-full` | Run complete pipeline end-to-end with mode selection |
| `/ledger-init` | Initialize workspace with brief and pillar map |
| `/ledger-research` | Parallel evidence collection across 8 pillars |
| `/ledger-synthesize` | Per-pillar + cross-pillar synthesis |
| `/ledger-decide` | Make explicit decisions with trade-offs |
| `/ledger-spec` | Generate constrained PRD + architecture |
| `/ledger-plan` | Create implementation plan with milestones |
| `/ledger-update` | Apply learnings with impact report |

### Execution Modes

| Mode | Parallelism | Best For |
|------|-------------|----------|
| `--mode optimizer` | 3 agents/pillar | Standard projects, overnight runs |
| `--mode tokenburner` | 30+ agents/pillar | Hackathons, rapid exploration |
| `--mode ralph` | Stop hook autonomous | Walk-away overnight execution |

Add `--self-improve` to any mode for gap analysis loops.

### Installation

```bash
# Add the marketplace (one-time setup)
claude plugin marketplace add synaptiai/synapti-marketplace

# Install the plugin
claude plugin install context-ledger
```

### The Complete Pipeline

```
/ledger-init → /ledger-research → /ledger-synthesize → /ledger-decide → /ledger-spec → /ledger-plan
     │              │                    │                   │               │             │
     ▼              ▼                    ▼                   ▼               ▼             ▼
  Brief +       Evidence            Synthesis           Decisions        PRD +          Plan
  Pillars       Objects               Files              + Risks        Arch           + Tests
```

**[Full Context Ledger Documentation →](./plugins/context-ledger/README.md)**

---

## Featured: Decipon

**Decipon** implements the **NCI (Narrative Credibility Index) Protocol** — a pattern-based system for detecting manipulation, propaganda, and disinformation in content. Unlike fact-checkers, Decipon analyzes *how* content tries to influence people, not whether claims are true or false.

### Key Insight

> A factually accurate article can still use manipulation techniques. A false claim can be presented without manipulation. Decipon detects the **techniques**, not the truth value.

### Installation

```bash
# Add the marketplace (one-time setup)
claude plugin marketplace add synaptiai/synapti-marketplace

# Install the plugin
claude plugin install decipon
```

### Commands

| Command | Description |
|---------|-------------|
| `/decipon:score <content>` | Quick manipulation score (0-100) for rapid triage |
| `/decipon:analyze <content>` | Full 20-category NCI analysis with dual perspectives |
| `/decipon:verify <content>` | Fact-check claims using deep research methodology |
| `/decipon:report <content>` | Generate formal JSON/Markdown report for archiving |
| `/decipon:deep-research <topic>` | Comprehensive research using Time-Tested Diffusion |
| `/decipon:quick-research <question>` | Quick research with source verification |
| `/decipon:critique <content>` | Red team adversarial critique |

### Recommended Workflow

```
┌─────────┐     ┌─────────┐     ┌─────────┐     ┌─────────┐
│  Score  │ ──▶ │ Analyze │ ──▶ │ Verify  │ ──▶ │ Report  │
│ (0-100) │     │(if >25) │     │(if >50) │     │(archive)│
└─────────┘     └─────────┘     └─────────┘     └─────────┘
```

### Severity Scale

| Score | Indicator | Recommended Action |
|-------|-----------|-------------------|
| 0-25 | Low [·] | Normal consumption |
| 26-50 | Moderate [!] | Verify key claims |
| 51-75 | High [!!] | Cross-reference sources, strong skepticism |
| 76-100 | Severe [!!!] | Likely manipulation |

### The NCI Framework

Analyzes 20 manipulation categories across 5 composite factors:

| Factor | Weight | What It Detects |
|--------|--------|-----------------|
| Emotional Manipulation | 25% | Fear, urgency, manufactured outrage |
| Suspicious Timing | 20% | Convenient emergence, beneficiary patterns |
| Uniform Messaging | 20% | Coordinated talking points, bandwagon effects |
| Tribal Division | 15% | Us-vs-them framing, false dilemmas |
| Missing Information | 20% | Context gaps, cherry-picking, logical fallacies |

**[Full Decipon Documentation →](./plugins/decipon/README.md)**

---

## Featured: gh-workflow

**gh-workflow** provides a complete GitHub development workflow — from issue creation through releases — that works with any repository without hardcoded configuration.

### Why gh-workflow?

Traditional approaches to GitHub automation often break when:
- Repository settings change (branch renamed, labels modified)
- Teams customize their workflow conventions
- Commands assume specific project structures

**gh-workflow solves this through dynamic detection** — every command discovers your repository's actual configuration at runtime.

### Key Insight

> Issues that specify implementation details ("add a component to src/views/") become obsolete when code is refactored. **Solution-agnostic issues** describe *what* should happen, not *how* — surviving any refactoring.

### What Makes It Different

| Feature | Benefit |
|---------|---------|
| **Dynamic Detection** | Auto-detects default branch, labels, and repo settings — no hardcoding |
| **Solution-Agnostic Issues** | Issues describe requirements, not implementation — survives refactoring |
| **Interactive Workflows** | Guided prompts at decision points prevent mistakes |
| **Complete Lifecycle** | Single plugin covers issues → implementation → review → merge → release |
| **Verification Loops** | Bounded fix-verify cycles (max 3 iterations) enforce "iterate until green" |
| **Parallel Agent Pipeline** | Dispatches code-reviewer, convention-checker, and test-runner simultaneously |
| **Runtime Verification** | Verifies implementation works when running (dev server, API, E2E tests) |
| **Evidence-Based Assertions** | Requires file:line citations for code behavior claims |

### Commands

| Command | What It Does |
|---------|-------------|
| `/gh-workflow:gh-status` | View workflow status (assigned issues, open PRs, review requests) |
| `/gh-workflow:gh-issue` | Create issues that focus on requirements, not implementation |
| `/gh-workflow:gh-start <N>` | Assign issue, create branch, implement with task tracking |
| `/gh-workflow:gh-start-auto <N>` | Take an issue to a PR, repeating review and fix until no findings remain |
| `/gh-workflow:gh-commit` | Context-aware commits with change classification |
| `/gh-workflow:gh-pr` | Create PR with full review and reviewer suggestions |
| `/gh-workflow:gh-review <N>` | Systematic PR review with checklist and feedback |
| `/gh-workflow:gh-address <N>` | Address review comments on a PR |
| `/gh-workflow:gh-merge <N>` | Safely merge approved PRs |
| `/gh-workflow:gh-resolve` | Resolve merge conflicts on a branch or PR |
| `/gh-workflow:gh-explain` | Load the decisions, diff and issue behind a change for Q&A |
| `/gh-workflow:gh-security-review` | Security review of the branch's changes |
| `/gh-workflow:gh-release` | Create releases with automatic changelog generation |
| `/gh-workflow:gh-setup` | Generate project-specific workflow configuration |

### Installation

```bash
# Add the marketplace (one-time setup)
claude plugin marketplace add synaptiai/synapti-marketplace

# Install the plugin
claude plugin install gh-workflow
```

### The Complete Development Cycle

```
/gh-status → /gh-issue → /gh-start → /gh-commit → /gh-pr → /gh-review → /gh-address → /gh-merge → /gh-release
     │            │            │            │          │          │            │            │            │
     ▼            ▼            ▼            ▼          ▼          ▼            ▼            ▼            ▼
  View        Create      Branch +    Context-   Full PR    Review      Address      Merge       Tag +
  status      issue      implement    aware      review       PR       comments       PR       changelog
                                     commits    + suggest
```

**[Full gh-workflow Documentation →](./plugins/gh-workflow/README.md)**

---

## Featured: Flow

**Flow** replaces command-driven GitHub workflow automation with a **skill-driven** approach. Instead of encoding logic in commands, Flow composes reusable skills that compound team knowledge across sessions.

### Key Insight

> Commands tell agents *what to do*. Skills teach agents *how to think*. When knowledge lives in composable skills instead of monolithic commands, it compounds — every session makes the next one better.

### What Makes It Different

| Feature | Benefit |
|---------|---------|
| **Composable Skills** | 32 reusable skills — commands compose skills, not duplicate logic |
| **Three-Tier Safety** | Autonomous (commits), journal (push/PR), confirm (merge/release). Hooks block force-pushes, destructive commands, exposed secrets and merges with unfinished checks; merge and release always ask first |
| **Durable Goals** | `/flow start` records the issue's acceptance criteria as a goal with verification commands. A Stop hook warns when a session ends before the evidence shows them met, and can be set to block the stop instead |
| **Learning Loop** | Decision journal captures patterns; `/flow learn` proposes new skills from experience |
| **Agent Teams** | Parallel + adversarial review teams where reviewers challenge each other's findings |
| **LSP Code Intelligence** | Leverages language server go-to-definition, find-references, hover, and diagnostics across EXPLORE, CODE, VERIFY, and REVIEW phases |
| **Visual Verification** | Screenshot-based runtime verification for UI changes, including clicking and typing through the changed user flow |

### Commands

| Command | What It Does |
|---------|-------------|
| `/flow start <issue>` | Assign issue, create branch, decompose tasks, implement |
| `/flow issue [topic]` | Create a well-crafted GitHub issue |
| `/flow commit` | Classify changes, flag anomalies, create atomic commits |
| `/flow pr` | Full review pipeline + PR creation |
| `/flow review <pr>` | Multi-faceted code review (single or team) |
| `/flow address <pr>` | Systematic feedback resolution |
| `/flow merge <pr>` | Merge with prerequisite verification (Tier 3) |
| `/flow resolve [pr or branch]` | Resolve merge conflicts and verify the result |
| `/flow release <type>` | Release in two runs: a release PR that bumps the version files and changelog, then, after it is merged, the tag and GitHub release (Tier 3) |
| `/flow status` | Read-only workflow overview |
| `/flow learn` | Analyze decision patterns, propose new skills |
| `/flow setup` | Initialize flow for a repository |
| `/flow explain` | Interactive Q&A about decisions |
| `/flow brainstorm [topic]` | Explore approaches before implementation |
| `/flow debug [error]` | Structured debugging with root cause analysis |
| `/flow design [feature]` | Architecture discussion and design validation |

Six further commands — `goal`, `workflow`, `trigger`, `run`, `resume` and `watch` — inspect and drive the goals, workflows, triggers and runs Flow keeps under `.flow/`. The intent commands above manage these for you.

### Installation

```bash
# Add the marketplace (one-time setup)
claude plugin marketplace add synaptiai/synapti-marketplace

# Install the plugin
claude plugin install flow
```

### The Complete Development Cycle

```
/flow start → /flow commit → /flow pr → /flow review → /flow address → /flow merge → /flow release
     │             │             │            │              │              │              │
     ▼             ▼             ▼            ▼              ▼              ▼              ▼
  Branch +     Classify +    Review +     Quality       Resolve        Merge +        Release PR,
  implement    atomic        agents       check         feedback       cleanup       then tag +
               commits       + PR                                     (Tier 3)       GitHub release
```

**[Full Flow Documentation →](./plugins/flow/README.md)**

---

## Featured: Dossier

Documentation that cannot quietly become false.

### Key Insight

Documentation does not fail by being missing. It fails by staying confident while the system moves underneath it — and a reader cannot tell the difference between a fact that was checked yesterday and one that was true two years ago. Dossier makes every claim carry its own evidence, its own state, and its own expiry, so a stale sentence is visible as stale rather than as fact.

### What Makes It Different

- **No assertion without a ledger row.** Every material claim cites an `EV-####` row recording the source, the authority level, when it was observed, and how long it stays fresh. If a claim cannot be cited, it is written as "Unknown" rather than dropped.
- **Six claim states, not two.** Verified, corroborated, reported, inferred, unknown, not applicable. Only verified and corroborated claims may appear unqualified in a public document.
- **Verification by falsification.** Three passes attempt to break the documentation rather than confirm it — one auditing evidence integrity, one executing end-to-end traces against the sources, one reading as six different personas. Their independence is architectural: separate contexts, `memory: none`, and a skill firewall that keeps merge logic out of every verifier.
- **A gate that cannot certify itself.** Nineteen conjunctive conditions. Twelve are mechanical and can only ever prove a package *unreleasable*; the other seven need a model to read the package, and passing requires that judgment. A package that scores 100 still fails if one condition fails.
- **Public claims are gated on approval.** No sentence reaches a public document without an approved row in the claim register, and a scan blocks internal identifiers, credentials, and unregistered assertions before publication.
- **Post-merge automation.** `/dossier:setup` scaffolds a GitHub Actions workflow that regenerates the affected documents after a pull request merges and opens a documentation PR. Three jobs split by privilege: the agent job holds no write token, and the job that holds one runs no agent.

### Commands

| Command | Purpose |
|---------|---------|
| `/dossier:init` | Resolve engagement scope and scaffold the 23-file package |
| `/dossier:baseline` | Inventory evidence, model the project, draft the package |
| `/dossier:audit` | Three independent verification passes |
| `/dossier:reconcile` | Merge findings, publish the pre-repair table, apply repairs |
| `/dossier:gate` | Scorecard plus the 19-condition release gate |
| `/dossier:claim` | Verdict on whether a sentence may be published |
| `/dossier:refresh` | Re-document only what a change actually affected |
| `/dossier:setup` | Wire the post-merge documentation refresh |
| `/dossier:status` | Completeness, register counts, staleness, last verdict |

### Installation

```bash
claude plugin marketplace add synaptiai/synapti-marketplace
claude plugin install dossier
```

### Dogfooding

This marketplace documents itself with dossier. The package is in [`docs/dossier/`](./docs/dossier/). Its evidence runs to 2026-09-10, and no gate verdict has been issued for it: the last audit round scored the package below the release floor, and its findings table says what stands in the way. Start at [`00-control/documentation-index.md`](./docs/dossier/00-control/documentation-index.md).

---

## Featured: Thanos

A read-only reviewer that lists what a change, a design document or a subsystem could do without.

### What It Does

- **The Snap.** Every review starts with what could be removed, merged or collapsed, and for each item gives why it probably exists, the cost of removing it, the simpler alternative and a confidence. An empty Snap is allowed and is never padded.
- **Six stones.** Other findings are filed under one of six lenses: Soul (purpose), Mind (cognitive load), Reality (honest names and interfaces), Space (boundaries), Power (leverage against bloat) and Time (cost over a year).
- **A verdict.** INEVITABLE (ship it), UNBALANCED (sound direction, needs rework, with the path) or SNAP (rethink the approach, with the simpler one named).
- **Essential complexity is kept.** It never proposes removing security, input validation, error handling, tests, data integrity, accessibility, production observability or compliance work.
- **Read-only.** It recommends; you decide. It never edits files.

### Commands

| Command | Purpose |
|---------|---------|
| `/thanos:snap` | Review the current branch, a ref range, a commit, a design document or a code path |
| `/thanos:rethink` | The smallest version of a subsystem that delivers its essence, and a safe stepwise path there |

### Installation

```bash
claude plugin marketplace add synaptiai/synapti-marketplace
claude plugin install thanos@synapti-marketplace
```

Requires `bash` and `git`; on Windows, run Claude Code with Git Bash. See the [plugin README](./plugins/thanos/) for the output format and an example review.

---

## Featured: Agent Capability Standard

**Agent Capability Standard** is a technical specification for building AI agents with structural reliability. It implements "Grounded Agency" — a framework ensuring agents operate with evidence-backed claims rather than hallucinations.

> **External Repository**: This plugin is maintained at [synaptiai/agent-capability-standard](https://github.com/synaptiai/agent-capability-standard). The marketplace installs it from that repository at a pinned commit; it is not part of this tree.

### Why Agent Capability Standard?

Most AI agents today operate with:
- **Hallucinated capabilities** — claiming skills they can't verify
- **Opaque decision-making** — no audit trail for actions taken
- **Brittle error handling** — mutations without rollback options
- **Implicit contracts** — undefined inputs/outputs between components

### Key Insight

> If an agent can't prove it has a capability, it shouldn't claim to have it. Agent Capability Standard enforces grounded capabilities with explicit contracts and audit trails.

### What Makes It Different

| Feature | Benefit |
|---------|---------|
| **36 Atomic Capabilities** | Minimal, composable building blocks across 9 cognitive layers |
| **Typed Contracts** | Explicit input/output schemas between capabilities |
| **Safety-by-Construction** | Mutations require checkpoints; rollback always possible |
| **Audit Trails** | Complete action lineage and provenance for every operation |
| **Reference Workflows** | Battle-tested patterns for common agent tasks |

### The 9 Capability Layers

| Layer | Count | Purpose |
|-------|-------|---------|
| Perceive | 4 | Retrieval, searching, observation, reception |
| Understand | 6 | Detection, classification, measurement, prediction |
| Reason | 4 | Planning, decomposition, critique, explanation |
| Model | 5 | State, transition, attribution, grounding, simulation |
| Synthesize | 3 | Generation, transformation, integration |
| Execute | 3 | Execution, mutation, sending |
| Verify | 5 | Verification, checkpointing, rollback, auditing |
| Remember | 2 | Persistence, recall |
| Coordinate | 4 | Delegation, synchronization, invocation, inquiry |

### Reference Workflows

| Workflow | Purpose |
|----------|---------|
| `debug_code_change` | Systematic debugging with evidence collection |
| `world_model_build` | Construct grounded world models |
| `capability_gap_analysis` | Identify missing capabilities |
| `digital_twin_bootstrap` | Initialize agent mirrors |
| `digital_twin_sync_loop` | Maintain synchronized state |

### Installation

```bash
# Add the marketplace (one-time setup)
claude plugin marketplace add synaptiai/synapti-marketplace

# Install the plugin
claude plugin install agent-capability-standard
```

**[Full Agent Capability Standard Documentation →](https://acs.synapti.ai/)**

---

## Repository Structure

```
synapti-marketplace/
├── README.md                          # This file
├── AGENTS.md                          # Rules for coding agents working in this repository
├── .claude-plugin/
│   └── marketplace.json               # Marketplace configuration
├── .github/workflows/                 # CI (see Development below)
├── docs/                              # Dossier package, Windows support policy, brainstorms, workshop
├── scripts/                           # Plugin version check, Desktop skill packaging
├── tests/                             # Repository-level checks (tests/run-all.sh)
└── plugins/
    ├── ai-first-org-design-kit/       # Organizational design for AI
    │   ├── .claude-plugin/
    │   │   └── plugin.json            # Plugin metadata
    │   ├── README.md                  # Full plugin documentation
    │   ├── shared/                    # Foundational concepts
    │   │   └── concepts.md            # Vocabulary all skills reference
    │   └── skills/                    # 14 organizational design skills + router
    │       ├── ai-first-kit/          # Router (entry point)
    │       ├── coordination-audit/    # Diagnose time allocation
    │       ├── org-genome-builder/    # Encode organizational identity
    │       ├── specification-writer/  # Create agent-ready specs
    │       ├── quality-gate-designer/ # Convert approvals to gates
    │       ├── holdout-evaluator/     # Validate gates against hidden scenarios
    │       ├── governance-architect/  # Design governance ecosystem
    │       ├── role-value-mapper/     # Design specification-first roles
    │       ├── political-navigator/   # Navigate change resistance
    │       ├── operationalize/        # Bridge design to agent consumption
    │       ├── evolution-auditor/     # Post-deployment learning loop
    │       ├── agent-builder/         # Role-specific agent configs
    │       ├── maturity-ladder/       # Per-role AI adoption maturity matrix
    │       ├── adoption-sprint-designer/ # Structured adoption sprints
    │       └── usage-policy-writer/   # Human-facing AI usage policy
    │
    ├── context-ledger/                # Evidence-based product development
    │   ├── .claude-plugin/
    │   │   └── plugin.json            # Plugin metadata
    │   ├── README.md                  # Full plugin documentation
    │   ├── agents/                    # 5 specialized agents
    │   ├── commands/                  # 8 pipeline commands
    │   ├── skills/                    # 5 methodology skills
    │   └── templates/                 # Evidence/decision templates
    │
    ├── decipon/                       # Content analysis plugin
    │   ├── .claude-plugin/
    │   │   └── plugin.json            # Plugin metadata
    │   ├── README.md                  # Full plugin documentation
    │   ├── agents/                    # 5 specialized AI agents
    │   ├── commands/                  # 7 user-facing commands
    │   └── skills/                    # 2 methodology implementations
    │
    ├── dossier/                       # Evidence-first project documentation
    │   ├── .claude-plugin/
    │   │   └── plugin.json
    │   ├── README.md
    │   ├── agents/                    # 6 agents (collector, drafter, three passes, scorer)
    │   ├── commands/                  # 9 commands
    │   ├── skills/                    # 10 skills
    │   ├── hooks/                     # Output-root, claim and merge guards
    │   ├── bin/                       # Gate, scan and scaffold scripts
    │   ├── templates/                 # Package and CI workflow templates
    │   └── tests/                     # Test suite (tests/run.sh)
    │
    ├── flow/                          # Skill-driven workflow
    │   ├── .claude-plugin/
    │   │   └── plugin.json
    │   ├── README.md
    │   ├── agents/                   # 10 specialized agents
    │   ├── commands/                 # 23 workflow commands (17 work + 6 runtime/admin)
    │   ├── hooks/                    # Safety, tier, ledger, goal and session hooks; shims/ holds the git and gh tier wrappers
    │   ├── bin/                      # Helper scripts the commands and hooks call
    │   ├── skills/                   # 32 composable skills
    │   ├── workflows/                # Process definitions for each command
    │   ├── triggers/                 # Trigger templates /flow:watch fills
    │   ├── schemas/                  # JSON Schemas for goals, workflows, triggers, runs, evidence and skill inputs
    │   ├── system-one/               # The questions Flow can ask a System One provider
    │   ├── templates/                # PR, issue, skill proposal templates
    │   ├── references/               # Safety tiers, checklists, manifests
    │   ├── evals/                    # Seeded-bug tasks and recorded eval runs
    │   └── tests/                    # Test suite (tests/run.sh), including end-to-end scenarios
    │
    ├── gh-workflow/                   # GitHub workflow plugin
    │   ├── .claude-plugin/
    │   │   └── plugin.json            # Plugin metadata
    │   ├── README.md                  # Full plugin documentation
    │   ├── agents/                    # 4 specialized agents
    │   │   ├── code-reviewer.md       # Code quality review
    │   │   ├── convention-checker.md  # Git convention validation
    │   │   ├── implementation-planner.md # Task breakdown
    │   │   └── test-runner.md         # Quality gate runner
    │   ├── commands/                  # 14 workflow commands
    │   │   ├── gh-status.md           # View workflow status
    │   │   ├── gh-issue.md            # Create issues
    │   │   ├── gh-start.md            # Start work on issue
    │   │   ├── gh-start-auto.md       # Issue to PR without stopping
    │   │   ├── gh-commit.md           # Context-aware commits
    │   │   ├── gh-pr.md               # Create PR with review
    │   │   ├── gh-review.md           # Review PRs
    │   │   ├── gh-security-review.md  # Security review of branch changes
    │   │   ├── gh-address.md          # Address PR comments
    │   │   ├── gh-resolve.md          # Resolve merge conflicts
    │   │   ├── gh-merge.md            # Merge approved PRs
    │   │   ├── gh-release.md          # Create releases
    │   │   ├── gh-explain.md          # Q&A about what was built
    │   │   └── gh-setup.md            # Setup workflow config
    │   ├── skills/                    # 7 skills
    │   │   ├── repo-config/           # Repository settings
    │   │   ├── capability-discovery/  # Environment detection
    │   │   ├── runtime-verification/  # Runtime verification (dev server, E2E)
    │   │   ├── suggest-users/         # Reviewer/assignee suggestions
    │   │   ├── decision-journal/      # Decision record per issue
    │   │   ├── comprehension-report/  # Architecture narrative for PR bodies
    │   │   └── merge-conflict-resolution/ # Conflict classification and resolution
    │   ├── references/                # Checklists and configuration reference
    │   └── templates/                 # Issue/PR templates
    │
    └── thanos/                        # Read-only simplicity reviewer
        ├── .claude-plugin/
        │   └── plugin.json
        ├── README.md
        ├── agents/                    # The thanos reviewer subagent
        ├── commands/                  # /snap and /rethink
        ├── skills/                    # thanos-doctrine, the review method
        ├── bin/                       # snap-target.sh, which works out what /snap reviews
        └── tests/                     # End-to-end suite (tests/e2e.sh) and fixtures
```

The marketplace installs Agent Capability Standard, Lead Scorer Outreach, and Prompt Decorators from pinned commits in their own repositories.

---

## For Plugin Developers

Want to contribute a plugin to the marketplace?

### Plugin Structure Requirements

Each plugin must include:

```
your-plugin/
├── .claude-plugin/
│   └── plugin.json       # Required: name, version, description
├── README.md             # Documentation
├── agents/               # AI agent definitions (optional)
├── commands/             # User-facing commands (optional)
└── skills/               # Skill implementations (optional)
```

### plugin.json Format

```json
{
  "name": "your-plugin",
  "version": "1.0.0",
  "description": "Brief description of what your plugin does",
  "author": { "name": "Your Name" },
  "license": "Apache-2.0",
  "keywords": ["relevant", "keywords"]
}
```

### Development and Testing

Agents working in this repository follow [`AGENTS.md`](./AGENTS.md): prefer end-to-end tests that leave a repeatable artifact, and do not write unit tests after the code. For flow, end-to-end tests use the harness in `plugins/flow/tests/lib/e2e.sh`.

| Suite | Run it with | What it covers |
|-------|-------------|----------------|
| Flow | `plugins/flow/tests/run.sh` | The flow plugin, including end-to-end scenarios that run the shipped command blocks and hooks in a scratch repository |
| Dossier | `plugins/dossier/tests/run.sh` | The dossier plugin |
| Thanos | `plugins/thanos/tests/e2e.sh` | How `/snap` picks its target, in scratch repositories; `--live` also runs real reviews with `claude -p` |
| Repository checks | `tests/run-all.sh` | Five standalone checks kept outside the plugin suites, such as the one that fails when a shell block in any plugin uses a bare `$1`, which Claude Code would replace with an argument |

CI workflows:

| Workflow | What it does |
|----------|--------------|
| Flow Plugin Tests | Flow suite and repository checks, on Ubuntu and macOS, when flow or `tests/` change |
| Dossier Plugin Tests | Dossier suite, marketplace registration, executable bits and shellcheck, when dossier changes |
| Thanos Plugin Tests | Thanos suite (no model calls) on Ubuntu and macOS, marketplace registration, executable bits and shellcheck, when thanos changes |
| Windows Hook Smoke | Runs flow's hooks under Git Bash on Windows, and on Ubuntu and macOS for comparison, when flow's hooks or scripts change (see [Windows support](./docs/windows-support.md)) |
| Marketplace Manifest | Each listed version matches the plugin's own `plugin.json`, and plugins from other repositories are pinned to a commit; also runs weekly |
| CodeQL | Code scanning on every pull request to `main`; also runs weekly |
| Package Desktop Skills | Builds the Desktop skill ZIPs and attaches them when a release is published |

A plugin that ships hooks, `bin/` scripts or inline shell blocks must declare how it supports Windows; [`docs/windows-support.md`](./docs/windows-support.md) sets out the options.

### Submission Process

1. Fork this repository
2. Add your plugin to `plugins/`
3. Update `.claude-plugin/marketplace.json` with your plugin entry
4. Submit a pull request with documentation

---

## License

This project is licensed under the [Apache License 2.0](LICENSE).

## Credits

**Author:** Daniel Bentes

**Organization:** [Synapti](https://synapti.ai)

**Repository:** [github.com/synaptiai/synapti-marketplace](https://github.com/synaptiai/synapti-marketplace)

---

<p align="center">
  <sub>Built for the Claude Code ecosystem</sub>
</p>
