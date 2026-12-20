# ImmQL

An unopinionated Auto-GraphQL lib for Ecto with whitelist/blacklist control. Works with any elixir server.

ImmQL reads your Ecto schemas and generates the GraphQL queries. You list the tables and fields. Types are not in the list, since they can be inferred from Ecto.

```elixir
defmodule MyApp.GraphQL do
  use ImmQL, otp_app: :my_app, repo: MyApp.Repo, auth: MyApp.GraphQLAuth

  whitelist [:posts, users: [:id, :email]]
end
```

[Get started](docs/GETTING_STARTED.md)

## What is included

| | | |
|---|---|---|
| **Whitelist and blacklist** | Choose tables and fields by name. Tokens and redacted fields stay hidden unless you name them | [Lists](docs/LISTS.md) |
| **Schemas by API** | Name your APIs, and the schemas they use are found for you | [APIs](docs/APIS.md) |
| **Queries and writes** | Get, list, create, update and delete, with filters, sorting, paging and associations | [Queries](docs/QUERIES.md) |
| **Any auth** | Wrap the auth system you already have. Limit actions, and the rows each user can reach | [Auth](docs/AUTH.md) |
| **Any server** | Phoenix, Bandit or your own. Inside your app, or detached as its own server | [Servers](docs/SERVERS.md) |
| **Several databases** | Give each app or table its own repo | [Databases](docs/DATABASES.md) |
| **Events** | Hear about each saved write, for live updates, jobs or audit logs | [Events](docs/EVENTS.md) |
| **Contained errors** | One failing field doesn't take down the rest, and nothing internal leaks | [Errors](docs/ERRORS.md) |

## Whitelist / blacklist

| Provided | Meaning |
|---|---|
| Only a whitelist | All other entities are blacklisted |
| Only a blacklist | All other entities are whitelisted |
| Both | A whitelist with exceptions |
| Neither | All schemas are allowed |

## Reference

[Options](docs/OPTIONS.md) · [Development](docs/DEVELOPMENT.md)
