# Getting started

## 1. Add it

```elixir
def deps do
  [{:imm_ql, github: "Macioa/imm_ql", tag: "v1.0.1"}]
end
```

## 2. List what to expose

```elixir
defmodule MyApp.GraphQL do
  use ImmQL, otp_app: :my_app, repo: MyApp.Repo, auth: MyApp.GraphQLAuth

  whitelist [:posts, users: [:id, :email]]
end
```

[More on lists](LISTS.md)

## 3. Wrap your auth

```elixir
defmodule MyApp.GraphQLAuth do
  @behaviour ImmQL.Auth

  def authenticate(request), do: MyApp.Auth.user_from(request)

  def authorize(user, action, schema, _record_or_params) do
    if MyApp.Auth.can?(user, action, schema), do: :ok, else: {:error, :not_allowed}
  end
end
```

No auth is `auth: false`. [More on auth](AUTH.md)

## 4. Serve it

Params in, plain map out. Call it from whatever server you run.

```elixir
MyApp.GraphQL.run(%{"query" => "{ listUsers { id email } }"}, request)
#=> %{data: %{"listUsers" => [%{"id" => "1", "email" => "a@b.c"}]}}
```

A plug is included for Phoenix, Bandit and other Plug servers.

```elixir
forward "/graphql", to: ImmQL.Plug, init_opts: MyApp.GraphQL
```

[More on servers](SERVERS.md)

## 5. Check what is exposed

In the same simple format as the lists:

```elixir
MyApp.GraphQL.list()
#=> [posts: [:id, :title, :author], users: [:id, :email]]
```

Writes are off until you allow them. [More on writing](QUERIES.md#writing)
