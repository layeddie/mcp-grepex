The [Yoke patch](https://github.com/layeddie/mcp-grepex/blob/main/benchmarks/yoke_native/yoke-0400.patch) integrates Grepex directly into Yoke so that **Ragex tools remain available without occupying the model's context window unnecessarily.**

It modifies just two Yoke files.

### 1. `server_manager.ex`

Registers the [Grepex adapter](https://github.com/layeddie/mcp-grepex/blob/main/benchmarks/yoke_native/adapter.ex) alongside the existing Ragex tools.

### 2. `session.ex`

Changes how Yoke presents tools to DeepSeek, replacing 112 Ragex definitions with three tools.

| Tool | Purpose |
|---|---|
| `search_ragex` | Discover relevant tools and their parameters |
| `invoke_ragex` | Execute a discovered tool |
| `ragex_status` | Count registered Ragex tools |

When DeepSeek invokes a discovered tool, the adapter translates it back into the original Ragex call before Yoke performs its native permission checks.

### What stays unchanged

- Yoke's mandatory system prompt
- Native permissions and approval checks
- Parallel tool execution
- Existing Ragex functionality and registration
- Other Yoke tools

### What we measured

| | Standard Yoke with Ragex | Patched Yoke |
|---|---:|---:|
| Visible tools | 134 | 25 |
| Initial input tokens¹ | 27,924 | 5,796 |
| Context reduction | — | **79.2%** |

¹ First caller-discovery test.

**The distinction between our two patches is important.**

- **Yoke patch** improves context efficiency and tool discovery.
- **Ragex patch** improves the accuracy of code analysis.

The Yoke patch is an experimental integration requiring the adapter and Grepex library. It currently targets Ragex specifically and doesn't yet provide a user-configurable opt-in switch or integrate the complete standalone multi-server Grepex proxy.
