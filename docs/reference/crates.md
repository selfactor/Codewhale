# Workspace crates

Generated from each `crates/*/Cargo.toml` by
`python3 scripts/docs/check-crates-reference.py --write`. Do not edit the
table by hand; change the crate's `description` and regenerate. How the crates
fit together is in [Architecture](../ARCHITECTURE.md).

| Crate | Path | What it is |
| --- | --- | --- |
| `stui-account-cli` | `crates/account-cli` | Selfactor TUI account, cloud computer and dispatch commands for the CLI |
| `stui-agent-contract` | `crates/agent-contract` | Fleet role, child authority and worker runtime profile contract shared by the engine and its clients |
| `stui-app-server` | `crates/app-server` | App-server transport for Selfactor TUI runtime integrations |
| `stui-app-server-protocol` | `crates/app-server-protocol` | Client wire contracts and schema exports for Selfactor TUI App Server |
| `stui-build-support` | `crates/build-support` | Shared build-script helpers for embedding Selfactor TUI build metadata |
| `stui-cli` | `crates/cli` | Agentic terminal facade for open-source and open-weight coding models |
| `stui-cloud-facts` | `crates/cloud-facts` | Fetch + verified disk cache for the Selfactor TUI cloud facts channel (facts/v1) |
| `stui-command-contract` | `crates/command-contract` | Prototype command capability and dispatch shapes for the staged TUI command extraction |
| `stui-commands` | `crates/commands` | Portable command handlers and diagnostic reports for Selfactor TUI |
| `stui-config` | `crates/config` | Config schema and precedence model for Selfactor TUI |
| `stui-core` | `crates/core` | Core runtime boundaries for Selfactor TUI |
| `stui-dependencies` | `crates/dependencies` | Selfactor TUI external tool resolution and bounded subprocess probes |
| `stui-engine` | `crates/engine` | Selfactor TUI engine: turn loop, tools, agents, context, sessions and model clients |
| `stui-error-taxonomy` | `crates/error-taxonomy` | Shared error categories, severities, and envelopes for Selfactor TUI |
| `stui-execpolicy` | `crates/execpolicy` | Execution policy and approval model for Selfactor TUI |
| `stui-hooks` | `crates/hooks` | Webhook and notification delivery support for Selfactor TUI |
| `stui-lane` | `crates/lane` | Lane registry and Runtime backends for Selfactor TUI workflow instances |
| `stui-localization` | `crates/localization` | Localization registry for Selfactor TUI's user-facing strings. |
| `stui-lsp` | `crates/lsp` | Selfactor TUI language server client and diagnostics |
| `stui-mcp` | `crates/mcp` | Bounded MCP guidance normalization for Selfactor TUI |
| `stui-memory` | `crates/memory` | Local, scoped, provenance-bearing memory and resumable state for Stui |
| `stui-models` | `crates/models` | Provider request/response models and intrinsic metadata projections for Selfactor TUI. |
| `stui-net` | `crates/net` | Selfactor TUI outbound network policy, guarded destinations and proxy resolution |
| `stui-notify` | `crates/notify` | Shared Selfactor TUI notification policy and local audio dispatch |
| `stui-palette` | `crates/palette` | Colour tokens, themes, and contrast math for Selfactor TUI's terminal UI. |
| `stui-paths` | `crates/paths` | User-scoped runtime path authority for Selfactor TUI |
| `stui-plugins` | `crates/plugins` | Plugin manifests, discovery, review, install and marketplace for Selfactor TUI |
| `stui-protocol` | `crates/protocol` | App-server protocol frames for Selfactor TUI runtime integrations |
| `stui-release` | `crates/release` | Shared Selfactor TUI release discovery and version comparison helpers |
| `stui-repl` | `crates/repl` | Selfactor TUI Python REPL runtime; the caller supplies the sandboxed command |
| `stui-runtime` | `crates/runtime` | Headless Selfactor TUI runtime, split out of the terminal UI one module at a time; no terminal UI dependency |
| `stui-sandbox` | `crates/sandbox` | Selfactor TUI command sandbox preparation and platform enforcement |
| `stui-sanitize` | `crates/sanitize` | Pure redaction and output sanitization without credential storage |
| `stui-secrets` | `crates/secrets` | Secret storage backends for Selfactor TUI, with OS keyring and file fallback, plus the shared pure secret-redaction and output-sanitization primitives |
| `stui-skill-install` | `crates/skill-install` | Selfactor TUI community-skill installer, package digests and skill frontmatter |
| `stui-skills` | `crates/skills` | Skill discovery, registry, mutation and bundled skills for Selfactor TUI |
| `stui-snapshot` | `crates/snapshot` | Selfactor TUI pre/post-turn workspace snapshots in a side git repo |
| `stui-state` | `crates/state` | Session/thread persistence and recovery model for Selfactor TUI |
| `stui-telemetry` | `crates/telemetry` | Anonymous, user-disableable product usage counting for Selfactor TUI |
| `stui-tools` | `crates/tools` | Tool invocation lifecycle, schema validation, and scheduler parallelism for Selfactor TUI |
| `stui-tui` | `crates/tui` | Terminal UI for open-source and open-weight coding models |
| `stui-tui-kit` | `crates/tui-kit` | Terminal rendering kit for Selfactor TUI: markdown, diff, text, scrolling, paste and link helpers. |
| `stui-util` | `crates/util` | Selfactor TUI shared utilities, confined workspace files, path identity and file locks |
| `stui-workflow` | `crates/workflow` | Typed Workflow IR and validation for Selfactor TUI |
| `stui-workflow-py` | `crates/workflow-py` | Dynamic Workflow runtime: pure-Rust sandboxed Monty Python scripts that dispatch Selfactor TUI subagents |
