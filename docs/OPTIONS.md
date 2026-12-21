# Options

```elixir
use ImmQL,
  otp_app: :my_app,
  repo: MyApp.Repo,
  auth: MyApp.GraphQLAuth
```

| Option | Default | |
|---|---|---|
| `:otp_app` | required | The app, or list of apps, with your Ecto schemas |
| `:apis` | `[]` | [Only the schemas these APIs use](APIS.md): `[:my_app_web]` |
| `:repo` | required | The Ecto repo |
| `:auth` | required | Your `ImmQL.Auth` module, or `false` |
| `:repos` | `[]` | [Apps or tables in another repo](DATABASES.md): `[my_app_auth: MyApp.AuthRepo, notes: MyApp.DocsRepo]` |
| `:operations` | `[:get, :list]` | `:all`, or a list. Per table: `[:get, :list, posts: :all]` |
| `:changesets` | `:changeset` | Per table: `[users: :registration_changeset]`. Two arguments, or three with the actor last |
| `:after_write` | none | [Told of each saved write](EVENTS.md): `&MyApp.Events.handle/3` |
| `:types` | `%{}` | GraphQL types of custom Ecto types |
| `:limit` | `50` | Rows in a list when the client sets no limit |
| `:max_limit` | `500` | The most rows a client can ask for |
| `:max_complexity` | off | The most fields one query can ask for |
| `:adapter` | camelCase | The Absinthe adapter that names things. `Absinthe.Adapter.Passthrough` keeps Ecto's names |

Tables are named as in the lists: by table name, or by schema module.

## Functions

| Function | |
|---|---|
| `run(params, request)` | Runs a query and returns a plain map |
| `list()` | The exposed tables and fields |
| `rebuild()` | Builds the GraphQL schema again |
