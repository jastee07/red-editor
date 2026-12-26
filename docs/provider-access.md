# Connecting a personal AI account

Red currently runs the user's local Claude Code process with Red's MCP tools. The other connections below are proposed. Keep manual editing available without an account.

## First run

On the first request for AI help, offer a provider picker. Show the detected account method and who bills for usage before sending footage or text. Offer **Connect** and **Use an API key** where supported. After authentication, return to the pending request and let the user send it. Offer **Switch account** and **Disconnect** in settings.

| Provider | Account path | API key path |
| --- | --- | --- |
| Claude | Let the user sign in inside the unmodified Claude Code client. Follow [Anthropic's commercial and authentication requirements](https://code.claude.com/docs/en/legal-and-compliance). Red cannot offer its own Claude.ai OAuth login or extract subscription tokens. | Use the user's Anthropic Console key through Claude Code. |
| ChatGPT | Add a local [Codex app-server](https://developers.openai.com/codex/app-server/) adapter. Use [Codex sign-in](https://developers.openai.com/codex/auth/) and its provider-hosted browser flow for eligible accounts. | Support a separately billed OpenAI API key through Codex. |
| Grok | Evaluate [Grok Build CLI](https://docs.grok.com/build/cli/reference) with `grok login`, headless mode and MCP. Verify permission for third-party integration and [plan coverage](https://docs.grok.com/build/agents-window/help/account-and-billing/pricing) before offering it. | Pass the user's [Grok API key](https://docs.x.ai/developers/quickstart) to the CLI using [XAI_API_KEY](https://docs.grok.com/build/settings/reference). |

## Implementation order

1. Separate Claude process startup and event parsing from the editor. Expose connection status, start, cancel and progress. Keep project access scoped to Red tools. Test with fake executables and no paid calls.
2. Add Codex first for browser sign-in. Validate the installed protocol version and restrict capabilities to the same Red tools before enabling it. Disable shell and unrelated filesystem access. Keep sessions separate by account and project.
3. Add key entry backed by macOS Keychain or Linux Secret Service. If storage is unavailable offer session-only use. Keep provider login tokens with the official client. Never put keys in command arguments or inherit them into media tools. Disconnect should clear Red's credentials and session without signing other apps out.
4. Test Grok Build in an isolated working directory with unrelated tools, hooks and MCP servers disabled. Test expired credentials, cancellation, quota limits, malformed calls and stale edits for every adapter. Never switch to metered billing or another provider without explicit consent.
