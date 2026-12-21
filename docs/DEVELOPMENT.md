# Development

## Dependencies

| Library | For |
|---|---|
| Ecto | Reading the schemas, generating the queries |
| Absinthe | Running GraphQL |
| Dataloader | Loading associations in batches |
| Plug | The optional `ImmQL.Plug` |

SQLite, Postgres and Bandit are only used by the tests.

## How it works

| Module | Does |
|---|---|
| `ImmQL` | The `use`, `whitelist` and `blacklist` macros, and `run/2` |
| `ImmQL.Config` | Checks the options |
| `ImmQL.Lists` | The whitelist and blacklist rules |
| `ImmQL.Apis` | Finds the schemas of the `:apis` option in the source |
| `ImmQL.Catalog` | Finds the Ecto schemas and applies the lists |
| `ImmQL.Types` | Ecto types to GraphQL types |
| `ImmQL.Schema` | Writes the Absinthe schema |
| `ImmQL.Resolver` | Asks the auth module, then reads or writes |
| `ImmQL.Query` | Filters, sorting and paging as Ecto queries |
| `ImmQL.Auth` | The auth behaviour |
| `ImmQL.Plug` | Serves it from a Plug server |

The Absinthe schema is built when the app runs, not when it compiles. With only a blacklist, or no list, ImmQL needs all of the app's schemas, and those aren't all there while the app is compiling.

## Tests

```sh
mix test
```

That uses SQLite. To run the same tests on Postgres, give a server on which the user can create databases. The tests create and drop their own.

```sh
IMM_QL_POSTGRES=ecto://postgres:postgres@localhost mix test --force
```
