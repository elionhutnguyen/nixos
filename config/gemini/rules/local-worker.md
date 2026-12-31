---
trigger: always_on
description: Auto-offload large read-only text tasks to local_worker MCP
---
# Local Worker (`local_worker` MCP)
- **Auto-call (`local_run`, `think=false`, `max_output_tokens<=1024`):** Non-sensitive, read-only summary/extraction/classification/boilerplate on `>4 KB`/`>100 lines` or `≥3` files expecting `≤768` output tokens.
- **Skip & Verify:** Skip for debugging, architecture, security, or mutations; silently fall back on battery/error (no retries); always verify output.
