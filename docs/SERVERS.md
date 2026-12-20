# Servers

## Phoenix

```elixir
# router.ex
forward "/graphql", ImmQL.Plug, MyApp.GraphQL
```

## Plug

```elixir
forward "/graphql", to: ImmQL.Plug, init_opts: MyApp.GraphQL
```

The plug takes JSON posts, whether or not `Plug.Parsers` has read the body. The conn goes to your auth module.

| Status | When |
|---|---|
| 200 | The query ran. GraphQL errors are in the body |
| 400 | The body isn't a JSON object, or has no query |
| 401 | `authenticate/1` returned an error |
| 405, 415 | Not a POST, or not JSON |

## Anything else

Decode the body, call `run/2`, encode the result:

```elixir
reply = body |> JSON.decode!() |> MyApp.GraphQL.run(headers) |> JSON.encode!()
```

The second argument goes to `authenticate/1` as it is.

## Build at boot

The GraphQL schema is built on the first request, or at boot when the module is in your supervisor. The second is better: mistakes in the lists show at once.

```elixir
children = [MyApp.Repo, MyApp.GraphQL]
```

## Detached

Put the module in an app of its own that depends on the app with your Ecto schemas. Nothing else of your project is needed.

```elixir
# apps/my_graphql/mix.exs
deps: [{:my_app, in_umbrella: true}, {:imm_ql, github: "Macioa/imm_ql", tag: "v1.0.0"}, {:bandit, "~> 1.5"}]
```

```elixir
# apps/my_graphql/lib/my_graphql/application.ex
children = [
  MyApp.Repo, # leave out if my_app starts it
  MyGraphQL,
  {Bandit, plug: {ImmQL.Plug, MyGraphQL}, port: 4001}
]
```

```elixir
# mix.exs
releases: [my_graphql: [applications: [my_graphql: :permanent]]]
```

Schemas in several apps are `otp_app: [:my_app, :my_app_auth]`. Tables in several repos are `repos: [notes: MyApp.DocsRepo]`.

## While developing

Edited lists apply at once. After changing an Ecto schema, restart or call `MyApp.GraphQL.rebuild()`.
