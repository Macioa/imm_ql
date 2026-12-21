defmodule ImmQL.Catalog do
  @moduledoc """
  Finds the Ecto schemas of the configured apps and keeps what the lists expose.

  A name in a list that matches no table or field raises, so a typo can't expose anything.
  """

  alias ImmQL.{Lists, Types}

  @doc "The exposed tables, sorted by name."
  def tables(config) do
    schemas = schemas(config)
    check_names!(config, schemas)

    visible = Enum.filter(schemas, &Lists.table?(config.whitelist, config.blacklist, names(&1)))
    check_shared!(visible)

    visible
    |> Enum.map(&table(&1, config))
    |> Enum.reject(&(&1.fields == []))
    |> name_types()
    |> link()
    |> Enum.sort_by(& &1.name)
  end

  @doc "The names a schema can be listed by, or the exposed field names of a table."
  def names(schema) when is_atom(schema), do: [table_name(schema), schema]
  def names(%{fields: fields, assocs: assocs}), do: Enum.map(fields ++ assocs, & &1.name)

  defp schemas(%{schemas: nil} = config) do
    for app <- apps(config), module <- modules(app), schema?(module), do: module
  end

  defp schemas(%{schemas: schemas, apis: apis}) do
    for module <- schemas, not schema?(module) do
      raise ArgumentError,
            "#{inspect(apis)} use the schema #{inspect(module)}, which can't be loaded. " <>
              "Add the app it is in to the deps of your GraphQL app"
    end

    schemas
  end

  defp apps(config), do: Enum.uniq(List.wrap(config.otp_app) ++ config.apis)

  defp modules(app) do
    Application.load(app)

    Application.spec(app, :modules) ||
      raise ArgumentError, "ImmQL can't find the app #{inspect(app)}"
  end

  # Embedded schemas have no source
  defp schema?(module) do
    Code.ensure_loaded?(module) and function_exported?(module, :__schema__, 1) and
      is_binary(module.__schema__(:source))
  end

  defp table_name(schema), do: String.to_atom(schema.__schema__(:source))

  defp table(schema, config) do
    {default, operations} = config.operations
    fields = fields(schema, config)
    key = schema.__schema__(:primary_key)

    usable_operations(%{
      name: table_name(schema),
      schema: schema,
      repo: repo(schema, config),
      fields: fields,
      assocs: assocs(schema, config),
      key: if(key -- Enum.map(fields, & &1.name) == [], do: key, else: []),
      changeset: changeset(schema, by_name(config.changesets, schema, :changeset), config.auth),
      operations: by_name(operations, schema, default)
    })
  end

  # Ecto schemas don't know their repo. The table's own entry goes first, then its app's.
  defp repo(schema, config) do
    apps = apps(config)

    app_repo =
      Enum.find_value(config.repos, config.repo, fn {name, repo} ->
        name in apps and schema in modules(name) and repo
      end)

    by_name(config.repos, schema, app_repo)
  end

  defp by_name(options, schema, default) do
    Enum.find_value(options, default, fn {name, value} -> name in names(schema) && value end)
  end

  # Phoenix generates changeset/3, which takes the current scope. That is the actor here, so it
  # needs auth.
  defp changeset(schema, name, auth) do
    cond do
      function_exported?(schema, name, 2) -> {name, 2}
      auth && function_exported?(schema, name, 3) -> {name, 3}
      true -> nil
    end
  end

  # One row is found by its key, so the key has to be exposed. Writes go through a changeset.
  defp usable_operations(%{changeset: changeset, key: key} = table) do
    without_key = if key == [], do: [:get, :update, :delete], else: []
    without_changeset = if changeset, do: [], else: [:create, :update]

    %{table | operations: table.operations -- (without_key ++ without_changeset)}
  end

  defp fields(schema, config) do
    secrets = Lists.secrets(schema)

    stored =
      for field <- schema.__schema__(:fields),
          exposed?(config, schema, field, field in secrets),
          do: field(schema, field, schema.__schema__(:type, field), false, config)

    virtual =
      for field <- schema.__schema__(:virtual_fields),
          exposed?(config, schema, field, true),
          do: field(schema, field, schema.__schema__(:virtual_type, field), true, config)

    stored ++ virtual
  end

  defp field(schema, name, type, virtual?, config) do
    %{
      name: name,
      ecto: type,
      type: Types.graphql(type, config.types),
      virtual?: virtual?,
      key?: name in schema.__schema__(:primary_key)
    }
  end

  # has_many :through has no table of its own. It is reached by nesting the two associations.
  defp assocs(schema, config) do
    for name <- schema.__schema__(:associations),
        %{related: related, cardinality: cardinality} <- [schema.__schema__(:association, name)],
        exposed?(config, schema, name, false),
        do: %{name: name, many?: cardinality == :many, schema: related}
  end

  defp exposed?(config, schema, field, guarded?),
    do: Lists.field?(config.whitelist, config.blacklist, names(schema), field, guarded?)

  # Types are named after the schema module, or the table when two modules share a last name
  defp name_types(tables) do
    counts = tables |> Enum.map(&module_name/1) |> Enum.frequencies()

    for table <- tables do
      name = module_name(table)
      clash? = counts[name] > 1 or Types.reserved?(name)
      type = if clash?, do: Macro.camelize(Atom.to_string(table.name)), else: name
      Map.merge(table, %{type_name: type, type: String.to_atom(Macro.underscore(type))})
    end
  end

  defp module_name(table), do: table.schema |> Module.split() |> List.last()

  # An association shows when its own table does, and both are in one repo
  defp link(tables) do
    by_schema = Map.new(tables, &{&1.schema, &1})

    for table <- tables do
      linked =
        for assoc <- table.assocs,
            target = by_schema[assoc.schema],
            target.repo == table.repo,
            do: Map.merge(assoc, %{type: target.type, table: target.name})

      %{table | assocs: linked}
    end
  end

  defp check_shared!(schemas) do
    for {name, [_, _ | _] = shared} <- Enum.group_by(schemas, &table_name/1) do
      raise ArgumentError,
            "the table #{inspect(name)} has several schemas: #{inspect(shared)}. " <>
              "Name one by its module in the whitelist, or the others in the blacklist"
    end
  end

  defp check_names!(config, schemas) do
    {_default, operations} = config.operations

    for {name, fields} <- (config.whitelist || []) ++ config.blacklist do
      known = name |> matching!(schemas) |> Enum.flat_map(&all_fields/1)

      case if(fields == :all, do: [], else: fields -- known) do
        [] -> :ok
        unknown -> raise ArgumentError, "#{inspect(name)} has no fields #{inspect(unknown)}"
      end
    end

    table_repos = Keyword.drop(config.repos, apps(config))
    for {name, _} <- operations ++ table_repos ++ config.changesets, do: matching!(name, schemas)
  end

  defp matching!(name, schemas) do
    case Enum.filter(schemas, &(name in names(&1))) do
      [] -> raise ArgumentError, "ImmQL found no Ecto schema for #{inspect(name)}"
      found -> found
    end
  end

  defp all_fields(schema),
    do: Enum.flat_map([:fields, :virtual_fields, :associations], &schema.__schema__/1)
end
