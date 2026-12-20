lists = [whitelist: 1, blacklist: 1]

[
  import_deps: [:ecto, :absinthe, :plug],
  inputs: ["{mix,.formatter}.exs", "{lib,test}/**/*.{ex,exs}"],
  locals_without_parens: lists,
  export: [locals_without_parens: lists]
]
