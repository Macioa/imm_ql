defmodule ImmQL.Schema do
  @moduledoc """
  Writes the Absinthe schema of the exposed tables.

  Each table gets a module of its own, compiled side by side. One module for all of them takes
  many times longer to compile.
  """

  alias ImmQL.{Resolver, Types}

  @doc "Creates the Absinthe schema module."
  def create(module, tables, %{adapter: adapter}) do
    if not Enum.any?(tables, &(queries(&1, adapter) != [])) do
      raise ArgumentError, "ImmQL has nothing to query: no exposed table allows :get or :list"
    end

    parts = [
      {Module.concat(module, Comparisons), comparisons(tables)} | parts(module, tables, adapter)
    ]

    parts
    |> Task.async_stream(&part/1, timeout: :infinity)
    |> Stream.run()

    create(module, root(tables, Enum.map(parts, &elem(&1, 0)), adapter))
    module
  end

  defp create(module, body) do
    :code.purge(module)
    :code.delete(module)
    Module.create(module, body, Macro.Env.location(__ENV__))
  end

  defp parts(module, tables, adapter) do
    for table <- tables do
      fields = [queries: queries(table, adapter), mutations: mutations(table, adapter)]

      roots =
        for {kind, [_ | _] = fields} <- fields,
            do:
              define(
                :object,
                root_id(table, kind),
                Macro.camelize("#{root_id(table, kind)}"),
                fields
              )

      {Module.concat(module, table.type_name <> "Types"), types(table, adapter) ++ roots}
    end
  end

  defp part({module, definitions}) do
    create(
      module,
      quote do
        @moduledoc false
        use Absinthe.Schema.Notation
        unquote_splicing(definitions)
      end
    )
  end

  defp root(tables, parts, adapter) do
    mutations = imports(tables, :mutations, &mutations(&1, adapter))

    quote do
      @moduledoc false
      use Absinthe.Schema
      @schema_provider Absinthe.Schema.PersistentTerm

      import_types Absinthe.Type.Custom
      import_types ImmQL.Types
      unquote_splicing(for part <- parts, do: quote(do: import_types(unquote(part))))

      query do
        (unquote_splicing(imports(tables, :queries, &queries(&1, adapter))))
      end

      unquote(if mutations != [], do: quote(do: mutation(do: (unquote_splicing(mutations)))))

      def plugins, do: [Absinthe.Middleware.Dataloader | Absinthe.Plugin.defaults()]
    end
  end

  defp imports(tables, kind, fields) do
    for table <- tables,
        fields.(table) != [],
        do: quote(do: import_fields(unquote(root_id(table, kind))))
  end

  # Double underscores keep these clear of the types of the tables
  defp root_id(table, kind), do: :"#{table.type}__#{kind}"

  defp types(table, adapter) do
    inputs = for field <- table.fields, do: plain(field.name, type(field, table), adapter)

    [
      object(table, adapter),
      define(:input_object, :"#{table.type}_input", "#{table.type_name}Input", inputs)
    ] ++ enums(table) ++ filter_and_sort(table, adapter)
  end

  defp object(table, adapter) do
    fields =
      for field <- table.fields do
        type = type(field, table)
        plain(field.name, if(field.key?, do: {:required, type}, else: type), adapter)
      end

    assocs =
      for assoc <- table.assocs do
        type = if assoc.many?, do: {:list, {:required, assoc.type}}, else: assoc.type
        resolved(assoc.name, type, [], {:assoc, table.name, assoc.name}, adapter)
      end

    define(:object, table.type, table.type_name, fields ++ assocs)
  end

  defp enums(table) do
    for %{type: type} = field <- table.fields, {:enum, values} <- [item(type)] do
      name = "#{table.type_name}#{Macro.camelize("#{field.name}")}Enum"
      define(:enum, enum_id(field, table), name, for(value <- values, do: value(value)))
    end
  end

  defp value(value), do: quote(do: value(unquote(value)))

  defp item({:list, type}), do: item(type)
  defp item(type), do: type

  # The filter and sort of a table, over the fields that can be compared
  defp filter_and_sort(table, adapter) do
    case Enum.filter(table.fields, &Types.filterable?/1) do
      [] ->
        []

      fields ->
        filters = for field <- fields, do: plain(field.name, comparison_id(field, table), adapter)
        sorts = for field <- fields, do: plain(field.name, :sort_direction, adapter)

        [
          define(:input_object, :"#{table.type}_filter", "#{table.type_name}Filter", filters),
          define(:input_object, :"#{table.type}_sort", "#{table.type_name}Sort", sorts)
        ]
    end
  end

  # One comparison input for each type in use, shared by all tables
  defp comparisons(tables) do
    for(table <- tables, field <- table.fields, Types.filterable?(field), do: {field, table})
    |> Enum.uniq_by(fn {field, table} -> comparison_id(field, table) end)
    |> Enum.map(fn {field, table} ->
      id = comparison_id(field, table)

      fields =
        for comparison <- Types.comparisons(field.type) do
          quote do: field(unquote(comparison), unquote(ast(compared(comparison, field, table))))
        end

      define(:input_object, id, Macro.camelize(Atom.to_string(id)), fields)
    end)
  end

  defp compared(:in, field, table), do: {:list, {:required, type(field, table)}}
  defp compared(:is_null, _field, _table), do: :boolean
  defp compared(_comparison, field, table), do: type(field, table)

  defp comparison_id(field, table), do: :"compare_#{type(field, table)}"

  defp queries(table, adapter) do
    for operation <- [:get, :list], operation in table.operations do
      case operation do
        :get ->
          resolved(:"get_#{table.type}", table.type, key(table), {:get, table.name}, adapter)

        :list ->
          list(table, adapter)
      end
    end
  end

  defp list(table, adapter) do
    compared =
      if Enum.any?(table.fields, &Types.filterable?/1),
        do: [filter: :"#{table.type}_filter", sort: {:list, {:required, :"#{table.type}_sort"}}],
        else: []

    args = compared ++ [limit: :integer, offset: :integer]
    type = {:list, {:required, table.type}}
    resolved(:"list_#{table.name}", type, args, {:list, table.name}, adapter)
  end

  defp mutations(table, adapter) do
    input = [input: {:required, :"#{table.type}_input"}]

    for operation <- [:create, :update, :delete], operation in table.operations do
      args =
        case operation do
          :create -> input
          :update -> key(table) ++ input
          :delete -> key(table)
        end

      name = :"#{operation}_#{table.type}"
      resolved(name, table.type, args, {operation, table.name}, adapter)
    end
  end

  defp key(table) do
    for %{name: name} = field <- table.fields,
        name in table.key,
        do: {name, {:required, type(field, table)}}
  end

  defp type(%{type: {:enum, _}} = field, table), do: enum_id(field, table)

  defp type(%{type: {:list, type}} = field, table),
    do: {:list, type(%{field | type: type}, table)}

  defp type(%{type: type}, _table), do: type

  defp enum_id(field, table), do: :"#{table.type}_#{field.name}_enum"

  defp ast({:required, type}), do: quote(do: non_null(unquote(ast(type))))
  defp ast({:list, type}), do: quote(do: list_of(unquote(ast(type))))
  defp ast(type), do: type

  defp define(kind, id, name, body) do
    quote do
      unquote(kind)(unquote(id), name: unquote(name)) do
        (unquote_splicing(body))
      end
    end
  end

  defp plain(id, type, adapter) do
    quote do: field(unquote(id), unquote(ast(type)), name: unquote(name(id, adapter)))
  end

  defp resolved(id, type, args, resolve, adapter) do
    args =
      for {arg, type} <- args,
          do: quote(do: arg(unquote(arg), unquote(ast(type)), name: unquote(name(arg, adapter))))

    quote do
      field unquote(id), unquote(ast(type)), name: unquote(name(id, adapter)) do
        (unquote_splicing(args))
        middleware unquote(Resolver), unquote(Macro.escape(resolve))
      end
    end
  end

  # The client's name is turned back before it is looked up. address_1 goes out as address1 and
  # would come back unknown, so the name is stored the way it comes back.
  defp name(id, adapter) do
    id |> Atom.to_string() |> adapter.to_external_name(:field) |> adapter.to_internal_name(:field)
  end
end
