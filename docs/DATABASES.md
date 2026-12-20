# Databases

`:repo` is the repo of every table. Name the exceptions in `:repos`, by app or by table:

```elixir
use ImmQL,
  otp_app: [:my_app, :my_app_auth, :my_app_billing],
  repo: MyApp.Repo,
  repos: [my_app_auth: MyApp.AuthRepo, my_app_billing: MyApp.BillingRepo, notes: MyApp.DocsRepo],
  auth: MyApp.GraphQLAuth
```

The most specific one is used: the table, then the app its schema is in, then `:repo`. An app has to be one of those in `:otp_app`. A name that is neither a table nor one of those apps raises.

An Ecto schema doesn't say which repo it belongs to. A table without the right repo is asked for in the wrong database, and answers with an [error](ERRORS.md).

Associations only appear between tables in the same repo.
