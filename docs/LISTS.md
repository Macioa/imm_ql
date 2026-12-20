# Lists

| Provided | Meaning |
|---|---|
| Only a whitelist | All other entities are blacklisted |
| Only a blacklist | All other entities are whitelisted |
| Both | A whitelist with exceptions |
| Neither | All schemas are allowed |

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

Two kinds of field only appear when the whitelist names them, even when everything else is exposed:

- fields marked `redact: true`
- virtual fields

Ecto can't know that a column such as `token_hash` is a secret if it isn't marked `redact: true`. With only a blacklist, or no list, check `MyApp.GraphQL.list()` for those, and after every new table.

Embeds and maps are one field. Redacted fields inside an embed are left out, and the lists can't name the other fields inside it.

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
