# Lists

| Provided | Meaning |
|---|---|
| Only a whitelist | All other entities are blacklisted |
| Only a blacklist | All other entities are whitelisted |
| Both | A whitelist with exceptions |
| Neither | All schemas are allowed |

```elixir
whitelist [:posts, :users]
blacklist posts: [:internal_notes]
```

With [`:apis`](APIS.md), this applies to the schemas your APIs use, and a blank list counts as not provided.

## Format

```elixir
whitelist [:posts, :comments, users: [:id, :email]]
```

- `:posts` is the table name, as in `schema "posts"`. Alone, it means all of its fields.
- `users: [...]` names single fields.
- In Elixir the `name: [...]` entries come after the bare ones.
- `whitelist` and `blacklist` can be called more than once. The entries add up.

## Associations

An association is listed by its name, like a field:

```elixir
whitelist [:posts, users: [:id, :email, :posts]]
```

It appears when the table it leads to is exposed too, and both tables are in the same repo. `has_many :through` doesn't appear: reach it by nesting the two associations.

## Secrets

Three kinds of field never appear unless the whitelist names the field itself. Whitelisting the table is not enough:

- tokens: names that end in `token`, `token_hash` or `token_digest`
- fields marked `redact: true`
- virtual fields

Tokens go by name because Phoenix doesn't mark its own. The `token` of `users_tokens`, from `mix phx.gen.auth`, is a live login. The other fields of that table do appear, so blacklist `:users_tokens` if clients have no use for it.

```elixir
whitelist [:users_tokens]                   # everything but the token
whitelist users_tokens: [:id, :token]       # the token too
```

A secret under another name, such as `api_key`, has to be marked `redact: true` or blacklisted. With only a blacklist, or no list, check `MyApp.GraphQL.list()` for those, and after every new table.

Embeds and maps are one field. Tokens and redacted fields inside an embed are left out, and the lists can't name the other fields inside it.

## What hidden means

A hidden table or field is not in the GraphQL schema. It can't be read, filtered by, sorted by, written or found through introspection, and validation errors don't name it.

## Mistakes

A name that matches no table or field raises, so a typo in a blacklist can't expose anything. Put the module in your supervisor to have that happen at boot, or call `list/0` in a test:

```elixir
test "what GraphQL exposes" do
  assert MyApp.GraphQL.list() == [posts: [:id, :title], users: [:id, :email]]
end
```

## Two schemas on one table

Use the module in place of the table name to say which one you mean:

```elixir
blacklist [MyApp.Legacy.User]
whitelist [{MyApp.Accounts.User, [:id, :email]}]
```
