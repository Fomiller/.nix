# Spec: Personal Agent Infrastructure (k3s / k3d)

## Goal

Run one shared set of Kubernetes manifests on two isolated environments so `claude`, `agy`, `omp`, and `kiro` share memory and background workflows without tying state to one harness:

- **`nimbus-mac` (personal):** deploys to the homelab k3s cluster (reachable over Tailscale).
- **`flock-mac` (work):** deploys locally to a `k3d` cluster on Docker Desktop (zero work data leaves the laptop).

## Architecture

```mermaid
flowchart LR
    subgraph Harnesses["Agent Harnesses (via Nix)"]
        C["Claude Code"]
        A["Antigravity (agy)"]
        O["omp"]
    end

    subgraph Config["~/dev/personal/.nix"]
        AC["programs/agent-common/<br/>AGENTS.md, skills, agents, ELI5"]
        MCP["programs/mcp-servers.nix<br/>per-host endpoint from userConfig"]
    end

    subgraph Cluster["Kubernetes (homelab k3s on nimbus | local k3d on flock)"]
        ING["Traefik Ingress"]
        MEM["Phase 1: mem0 MCP Server"]
        PG["Postgres + pgvector"]
        TMP["Phase 2: Temporal"]
        KAG["Phase 3: kagent / Substrate"]
    end

    AC --> C & A & O
    MCP --> C & A & O
    C & A & O -- "Streamable HTTP MCP" --> ING
    ING --> MEM
    MEM --> PG
    ING -.-> TMP
    ING -.-> KAG
```

## Isolation & Security Rules

- **Strict work/personal split:** `flock-mac` never connects to the personal homelab cluster. All work memory and transcripts stay inside the local `k3d` volume on `flock-mac`.
- **No secrets in Git:** API keys, DB passwords, and LLM provider keys come from local env/SOPS/Doppler, never committed in plaintext.
- **Harness-agnostic interface:** Every service exposes an MCP endpoint (Streamable HTTP) registered once in `modules/home-manager/programs/mcp-servers.nix`. Switching harnesses requires zero re-configuration.

## Phased Rollout

### Phase 1: Shared Memory (`mem0` + Postgres/pgvector) — MVP

Deliver shared cross-harness memory first.

- **Components:**
  - `postgres` (with `pgvector` extension) using a PersistentVolumeClaim (`local-path` storage class, built into both k3s and k3d).
  - `mem0` API + MCP server exposing a Streamable HTTP `/mcp` endpoint.
  - Traefik `Ingress` routing:
    - `flock` (local `k3d`): `http://mem0.localtest.me:8080/mcp`
    - `nimbus` (homelab): `https://mem0.<tailnet-domain>/mcp`
- **Nix wiring:**
  - Add `agentInfra.mem0Url` to `users` in `flake.nix` (per host).
  - Add optional `mem0` server block in `modules/home-manager/programs/mcp-servers.nix`.
  - Add `just` recipes to stand up, stop, and tear down the local `k3d` cluster on `flock`.
- **Done when:**
  - Store a fact in `claude`, recall it in `agy` and `omp` on the same Mac.
  - `k3d cluster stop agent-infra && k3d cluster start agent-infra` preserves stored memories.

### Phase 2: Durable Workflows (Temporal)

Add background execution for tasks that outlive a single terminal session or need retries.

- **Components:**
  - Temporal server (using the existing Postgres instance) + Temporal Web UI.
  - Thin MCP bridge or CLI worker for submitting and checking workflow runs from any harness.
- **Target use cases:**
  - Long-running multi-repo checks, scheduled summaries (`daily-summary` / `this-week-last-week`), or PR follow-up loops.
- **Done when:**
  - Any harness can trigger a test workflow, close the terminal, and query the result from another harness.

### Phase 3: Autonomous Agents (`kagent` + Substrate)

Add Kubernetes-native agents and control plane only after Phases 1–2 prove useful.

- **Components:**
  - `kagent` controller + CRDs for declarative agent definitions and Kubernetes-native tool execution.
  - `Substrate` (if still needed alongside Temporal and `kagent`) for agent orchestration and workspace isolation.
- **Done when:**
  - One real recurring task (e.g., cluster drift triage or PR review prep) runs autonomously and writes findings into `mem0`.

## Repo Layout

Manifests live inside `~/dev/personal/.nix/infra/` so both Macs sync one repo:

```text
~/dev/personal/.nix/
├── justfile                    # adds k3d up/down + apply recipes
└── infra/
    ├── base/
    │   ├── postgres/           # StatefulSet + pgvector + PVC
    │   ├── mem0/               # Deployment + Service + MCP server
    │   ├── temporal/           # Phase 2
    │   └── kagent/             # Phase 3
    └── overlays/
        ├── local-k3d/          # flock-mac: localhost/localtest.me Ingress, low resource requests
        └── homelab/            # nimbus-mac: Tailscale/TLS Ingress, homelab StorageClass
```

## Resource Budget (`flock-mac` local `k3d`)

Keep Docker Desktop overhead low on the work laptop:

| Phase | Est. RAM | Notes |
| --- | --- | --- |
| k3d control plane | ~500 MB | Single server node, `--agents 0` |
| Phase 1 (`postgres` + `mem0`) | ~400–600 MB | Always-on while working |
| Phase 2 (`temporal`) | ~600–900 MB | Optional profile; enable when needed |
| Phase 3 (`kagent` / `substrate`) | ~500 MB–1 GB | Optional profile; enable when needed |

## Locked Decisions

- **Manifest location:** `~/dev/personal/.nix/infra/` (Kustomize `base/` + `overlays/{local-k3d,homelab}`).
- **`mem0` LLM/embeddings backend on `flock`:** Local Ollama or AWS Bedrock (via Flock AWS profile) so work memories never leave Flock boundaries.
- **Local Kubernetes on `flock`:** `k3d` on Docker Desktop (already added to `modules/home-manager/common/default.nix`).
