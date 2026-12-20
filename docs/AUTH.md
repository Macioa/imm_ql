# Auth

ImmQL has no auth of its own. Your module answers three questions.

```elixir
defmodule MyApp.GraphQLAuth do
  @behaviour ImmQL.Auth
  import Ecto.Query

  # Who is it?
  def authenticate(conn) do
    case MyApp.Auth.user_from(conn) do
      nil -> {:error, :unauthenticated}
      user -> {:ok, user}
    end
  end

  # May they do this?
  def authorize(%{admin: true}, _action, _schema, _subject), do: :ok
  def authorize(_user, action, _schema, _subject) when action in [:get, :list], do: :ok
  def authorize(user, :update, MyApp.Post, %MyApp.Post{author_id: id}) when id == user.id, do: :ok
  def authorize(_user, _action, _schema, _subject), do: {:error, :not_allowed}

  # Which rows are theirs? Optional.
  def scope(user, MyApp.Post, query), do: where(query, account_id: ^user.account_id)
  def scope(_user, _schema, query), do: query
end
```

## authenticate/1

Gets whatever the server passed to `run/2`: a conn, a header map, a token. The actor you return can be anything. ImmQL only hands it back to the other two functions, and to [changesets with three arguments](QUERIES.md#writing).

An error stops the request. The plug answers it with a 401.

## authorize/4

| Action | Last argument |
|---|---|
| `:get`, `:list` | The arguments, such as `%{id: "1"}` or `%{filter: ...}` |
| `:create` | The input |
| `:update`, `:delete` | The record |

An association is asked for as the table it leads to, with `%{}` as the last argument: `:get` for one record, `:list` for many. It is asked once for all rows, not once per row.

The reason in `{:error, reason}` goes to the client when it is text or an atom. Anything else becomes "not authorized".

## scope/3

Narrows a query to the rows an actor may touch. It applies to every get, list, association, update and delete. Rows outside of it are "not found".

A created or updated row has to be inside the scope as well, or the write is rolled back. So an actor can't move a row into another account.

## No auth

`auth: false` lets everyone do everything the lists and `:operations` allow. Leaving the option out raises, so that can't happen by accident.
