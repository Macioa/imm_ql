# Schemas by API

In an umbrella with an app per API, such as an [Immutable Stack](https://github.com/Macioa/ImmutableStack) project, name the APIs. ImmQL finds the schemas they use.

```elixir
defmodule MyGraphQL do
  use ImmQL, apis: [:my_app_web], otp_app: :my_app, repo: MyApp.Repo, auth: MyGraphQL.Auth

  whitelist []
  blacklist []
end
```

## Lists

The [lists](LISTS.md) work as they do without `:apis`, over the schemas found:

| Provided | Meaning |
|---|---|
| Only a whitelist | All other detected schemas are blacklisted |
| Only a blacklist | All other detected schemas are whitelisted |
| Both | A whitelist with exceptions |
| Neither | All detected schemas are allowed |

A blank list counts as not provided. So removing the last entry of a whitelist exposes every detected schema. Without `:apis`, `whitelist []` still hides everything.

Tokens, redacted and virtual fields stay hidden as always. Naming a schema that wasn't found raises.

## What is found

While your module compiles, ImmQL reads the source of:

1. The API's controllers: `apps/<api>/lib/**/*_controller.ex`
2. The modules they name, such as contexts, and those that these name, until it reaches a schema

Only modules of the API itself and of the `:otp_app` apps are followed. A plug from an auth app doesn't bring in the auth app's schemas. To include those, name the auth app as an API.

| | |
|---|---|
| A new controller | Its schemas are exposed at the next compile |
| An association to a schema no API uses | Doesn't show |
| A schema whose name is built at run time | Isn't found |
| No schemas found | The server starts, and queries answer "nothing to query yet" |

Each schema's app has to be in the deps of the app with your GraphQL module.

## The saved file

The result is written to `priv/graphql_schemas.exs` in the app with your GraphQL module. Commit it: the diff shows what a change to an API exposes.

A [detached](SERVERS.md#detached) release can be compiled without the source of the APIs, as [imm_release_manager](https://github.com/Macioa/imm_release_manager) does. It is then built from this file.
