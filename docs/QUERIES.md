# Queries

For a schema `MyApp.Accounts.User` on the table `users`:

| Operation | GraphQL | Needs |
|---|---|---|
| `:get` | `getUser(id: ID!)` | The primary key to be exposed |
| `:list` | `listUsers(filter, sort, limit, offset)` | |
| `:create` | `createUser(input: UserInput!)` | A changeset |
| `:update` | `updateUser(id: ID!, input: UserInput!)` | The primary key and a changeset |
| `:delete` | `deleteUser(id: ID!)` | The primary key |

An operation a table can't do is left out. A composite key takes one argument per key field. When two schemas would get the same type name, or a name GraphQL uses itself, they are named after their tables.

## Reading

```graphql
{
  listPosts(
    filter: { views: { gte: 10 }, title: { like: "%ecto%" } }
    sort: [{ insertedAt: DESC }]
    limit: 20
    offset: 40
  ) {
    title
    author { email }
  }
}
```

| Comparison | For |
|---|---|
| `eq`, `ne`, `in`, `isNull` | All fields that can be filtered |
| `gt`, `gte`, `lt`, `lte` | Numbers, text, dates and times |
| `like` | Text |

All filters have to match. Lists, maps, embeds, binaries and virtual fields can't be filtered or sorted by. Rows with equal sort values are ordered by primary key, so pages don't overlap.

Associations load in one query per level, however many rows there are. They return all of their rows, without filter or limit. Set `:max_complexity` to refuse large queries.

## Writing

Writes are off until you allow them:

```elixir
use ImmQL, operations: [:get, :list, posts: :all], ...
```

Input goes through the `changeset/2` of your schema, which decides what is accepted. Use another one with `changesets: [users: :registration_changeset]`.

A changeset with three arguments, as Phoenix generates with scopes, gets what your `authenticate/1` returned as the third. For those, return the scope:

```elixir
def authenticate(%{assigns: %{current_scope: %{user: _} = scope}}), do: {:ok, scope}
def authenticate(_conn), do: {:error, :unauthenticated}
```

Such a changeset sets the owner of the row, and doesn't check who owned it before. Limit the rows with [scope/3](AUTH.md#scope3), or anyone logged in can take over a row by updating it. With `auth: false` there is nothing to pass, so these tables get no create or update. When a schema has both, the one with two arguments is used.

Validation errors come back as GraphQL errors with the field in `extensions`:

```json
{"message": "title can't be blank", "extensions": {"field": "title"}}
```

A field set to `null` is cleared, and a field left out stays as it is.

Only the changeset runs, not the other code around your own writes. To react to a write, see [Events](EVENTS.md).

## Types

| Ecto | GraphQL |
|---|---|
| `:id`, `:binary_id`, `Ecto.UUID` | `ID` |
| `:integer`, `:float`, `:boolean`, `:string` | `Int`, `Float`, `Boolean`, `String` |
| `:decimal`, `:date`, `:time` | `Decimal`, `Date`, `Time` |
| `:naive_datetime`, `:utc_datetime` | `NaiveDateTime`, `DateTime` |
| `Ecto.Enum` | An enum. `String` if a value isn't a valid GraphQL name |
| `{:array, type}` | A list |
| `:binary` | `Base64` |
| `:map`, embeds | `Json` |
| Custom types | By their column type, or else `Json` |

Set the type of a custom one yourself with `types: %{MyApp.Encrypted => :string}`.
