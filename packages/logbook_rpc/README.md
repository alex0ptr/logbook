# logbook_rpc

The local API of Logbook: JSON-RPC 2.0 over HTTP, described by the OpenRPC
contract "Logbook API" (version 1.2.0). It translates between JSON and the
`Logbook` facade of `logbook_core` and holds no business logic.

- `POST /v1/rpc` serves JSON-RPC 2.0. It listens on `127.0.0.1` only and
  every request needs `Authorization: Bearer <token>`.
- `POST /mcp` serves MCP over Streamable HTTP (JSON responses, no
  sessions) with the same token check and localhost binding. Every method of
  the OpenRPC document is a tool, named like the method with `.` replaced by
  `_`, with an input schema generated from its parameters; `lib/src/mcp.dart`
  builds them from the document, so a new method becomes a tool without more
  code. A failed call is a tool result with `isError`. Requests with a
  foreign `Origin` header are refused.
- `rpc.discover` returns the OpenRPC document, which lives in
  `lib/src/openrpc.dart` and is the source of truth: the server validates
  every call's params against it.
- Times go in as local time, UTC (`Z`) or with an offset and come out as UTC
  with `Z`; durations are ISO 8601 limited to `PT` with hours, minutes and
  seconds (ADR-0002).
- Errors carry a fixed numeric code per category and a stable
  `error.data.code`: `unauthorized` (-32001), `validation` (-32002),
  `not_found` (-32003), `conflict` (-32004).

v1 only changes in backwards-compatible ways: new methods, new optional
parameters and new result fields. When you add a method, describe it in the
document, implement it in `lib/src/api.dart` and give it a sample in
`test/conformance_test.dart`; the conformance test fails otherwise.

## Using it

Claude Code can talk to the MCP endpoint directly; the port and the token
are in `config.toml`:

```bash
claude mcp add --transport http logbook http://127.0.0.1:48213/mcp \
  --header "Authorization: Bearer <token>"
```

Claude Desktop needs a stdio bridge such as `mcp-remote`.
