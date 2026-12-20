# Events

ImmQL saves through your changeset and your repo. What your app does after its own writes, such as live updates, emails, jobs or an audit log, goes in `:after_write`.

```elixir
use ImmQL, after_write: &MyApp.GraphQLEvents.handle/3, ...
```

```elixir
defmodule MyApp.GraphQLEvents do
  def handle(action, record, _user) do
    topic = record.__struct__.__schema__(:source)
    Phoenix.PubSub.broadcast(MyApp.PubSub, topic, {action, record})
  end
end
```

| Argument | |
|---|---|
| action | `:create`, `:update` or `:delete` |
| record | The saved or deleted struct, with all of its fields, hidden ones too |
| actor | What your `authenticate/1` returned. `nil` with `auth: false` |

- It runs after the row is saved, in the process of the request. Refused and rolled back writes aren't told.
- What it returns is ignored. When it fails, that is logged, and the client still gets the result of the write.
- It makes the client wait, so hand slow work to a job or a task.
- It has to be a named function, like `&MyApp.GraphQLEvents.handle/3`.
- When you call `run/2` inside a transaction of your own, it runs before that transaction ends.

Rules that decide whether a write is allowed belong in the changeset or in [authorize/4](AUTH.md#authorize4).
