# Errors

An error only fails the field it came from. The others still load.

```json
{
  "data": { "listPosts": [{ "title": "Hello" }], "listInvoices": null },
  "errors": [{ "path": ["listInvoices"], "message": "pick an account first" }]
}
```

| What happened | The client sees |
|---|---|
| Your auth module refused | The reason it gave |
| A changeset is invalid | Each message, with the field in `extensions` |
| A row is missing, or out of scope | `not found` for a write, `null` for a get |
| An exception meant for clients | Its message |
| Any other exception | `something went wrong` |

## Exceptions meant for clients

Those with a `plug_status` from 400 to 499, as is usual in Elixir web apps:

```elixir
defmodule MyApp.AccountRequired do
  defexception message: "pick an account first", plug_status: 400
end
```

Any other exception can hold SQL or table names, so it goes to your log in full and not to the client. Error trackers that read the log see it as a crash, with its stack trace.

The HTTP status is 200 when the query ran, errors or not. Watch the log, not the status, for failures. An exception in `authenticate/1` isn't caught: there is no field to blame yet.
