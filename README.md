# ImmQL

An unopinionated Auto-GraphQL lib for Ecto with whitelist/blacklist control. Works with any elixir server.

ImmQL reads your Ecto schemas and generates the GraphQL queries. You list the tables and fields. Types are not in the list, since they can be inferred from Ecto.

```elixir
def deps do
  [{:imm_ql, github: "Macioa/imm_ql", tag: "v1.0.0"}]
end
```

## Whitelist / blacklist

**When only a whitelist is provided, all other entities are assumed blacklisted.**

```elixir
defmodule MyApp.GraphQL do
  use ImmQL, otp_app: :my_app, repo: MyApp.Repo, auth: MyApp.GraphQLAuth

  whitelist [:posts, users: [:id, :email]]
end
```

**When only a blacklist is provided, all other entities are assumed whitelisted.**

```elixir
blacklist [:audit_logs, users: [:locked_at]]
```

**When a whitelist and blacklist are both provided, it operates as a whitelist with exceptions.**

```elixir
whitelist [:posts, :users]
blacklist posts: [:internal_notes]
```

**When neither is provided, all schemas are allowed.**

```elixir
defmodule MyApp.GraphQL do
  use ImmQL, otp_app: :my_app, repo: MyApp.Repo, auth: MyApp.GraphQLAuth
end
```

A table name on its own means all of its fields. Tokens, and fields marked `redact: true` in Ecto, are never included unless the whitelist names the field.

See what is exposed, in the same simple format:

```elixir
MyApp.GraphQL.list()
#=> [posts: [:id, :title, :author], users: [:id, :email]]
```

[More on lists](docs/LISTS.md)

## Any auth

Wrap the auth system you already have in one module.

```elixir
defmodule MyApp.GraphQLAuth do
  @behaviour ImmQL.Auth

  def authenticate(request), do: MyApp.Auth.user_from(request)

  def authorize(user, action, schema, _record_or_params) do
    if MyApp.Auth.can?(user, action, schema), do: :ok, else: {:error, :not_allowed}
  end
end
```

No auth is `auth: false`. [More on auth](docs/AUTH.md)

## Any server

Params in, plain map out. Call it from whatever server you run.

```elixir
MyApp.GraphQL.run(%{"query" => "{ listUsers { id email } }"}, request)
#=> %{data: %{"listUsers" => [%{"id" => "1", "email" => "a@b.c"}]}}
```

A plug is included for Phoenix, Bandit and other Plug servers.

```elixir
forward "/graphql", to: ImmQL.Plug, init_opts: MyApp.GraphQL
```

It can live inside your app, or run detached as its own server. [More on servers](docs/SERVERS.md)

## Docs

| Page | Covers |
|---|---|
| [Lists](docs/LISTS.md) | Whitelist and blacklist rules, associations, secrets |
| [Auth](docs/AUTH.md) | Connecting any auth system, limiting rows per user |
| [Servers](docs/SERVERS.md) | Phoenix, Bandit, servers without Plug, running detached |
| [Queries](docs/QUERIES.md) | Reading, filtering, sorting, paging, writing, types |
| [Options](docs/OPTIONS.md) | Everything `use ImmQL` takes |
| [Development](docs/DEVELOPMENT.md) | How it works, and running the tests |
