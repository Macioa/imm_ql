defmodule ImmQL.Apis do
  @moduledoc """
  Finds the Ecto schemas an API uses, for the `:apis` option.

  Made for umbrellas with an app per API, such as Immutable Stack and Phoenix projects. While the
  GraphQL module compiles, the source of each API's controllers (`apps/<api>/lib/**/*_controller.ex`)
  is read, then that of the modules they name, until a schema is reached. Only modules of the API
  itself and of the `:otp_app` apps are followed, so a plug from another app brings nothing in.

  What was found is kept in `priv/graphql_schemas.exs` of the app with the GraphQL module. A
  release that holds only that app compiles without the API's source, and reads the file instead.
  """

  @saved "priv/graphql_schemas.exs"

  @doc "Adds the schemas of the config's `:apis`, found or saved. Without `:apis` nothing changes."
  def detect!(%{apis: []} = config, _module), do: config

  def detect!(config, module) do
    if sources?(config) do
      schemas = find(config)
      save!(module, schemas)
      %{config | schemas: schemas}
    else
      %{config | schemas: saved(module) || missing!(config)}
    end
  end

  @doc "Whether to compile again: the APIs use other schemas now, or the saved ones differ."
  def changed?(%{apis: []}, _module), do: false

  def changed?(%{schemas: schemas} = config, module),
    do: sources?(config) and (find(config) != schemas or saved(module) != schemas)

  # A component's release (imm_release_manager) compiles with only the files it needs. Part of an
  # API can be among them, and would pass for the whole.
  defp sources?(config) do
    System.get_env("IMM_RELEASE_SHAKE") != "true" and
      Enum.all?(config.apis, &File.dir?(Path.join(dir(&1), "lib")))
  end

  defp dir(app), do: "../#{app}"

  defp find(%{apis: apis} = config) do
    shared = List.wrap(config.otp_app)
    files = Map.new(Enum.uniq(apis ++ shared), &{&1, read_all(&1)})

    apis
    |> Enum.flat_map(&used_by(&1, files, shared))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp used_by(api, files, shared) do
    open = Enum.flat_map(Enum.uniq([api | shared]), &files[&1])
    by_module = for file <- open, module <- file.modules, into: %{}, do: {module, file}

    files[api]
    |> Enum.filter(&String.ends_with?(&1.path, "_controller.ex"))
    |> Enum.flat_map(& &1.names)
    |> follow(by_module, MapSet.new(), [])
  end

  # A schema is an end point. The tables it is associated with only count when they are named.
  defp follow([], _by_module, _seen, schemas), do: schemas

  defp follow([module | rest], by_module, seen, schemas) do
    file = by_module[module]
    now_seen = MapSet.put(seen, module)

    cond do
      file == nil or module in seen -> follow(rest, by_module, seen, schemas)
      module in file.schemas -> follow(rest, by_module, now_seen, [module | schemas])
      true -> follow(file.names ++ rest, by_module, now_seen, schemas)
    end
  end

  defp read_all(app), do: "#{dir(app)}/lib/**/*.ex" |> Path.wildcard() |> Enum.map(&read/1)

  # The modules and schemas a file defines, and every module it names
  defp read(path) do
    empty = %{path: path, modules: [], schemas: [], names: [], aliases: %{}, inside: []}
    ast = path |> File.read!() |> Code.string_to_quoted!(file: path)
    {_, file} = Macro.traverse(ast, empty, &{&1, enter(&1, &2)}, &{&1, leave(&1, &2)})

    %{file | names: file.names |> Enum.map(&full(&1, file.aliases)) |> Enum.uniq()}
  end

  defp enter({:defmodule, _, [{:__aliases__, _, parts} | _]}, %{inside: inside} = file) do
    module = Module.concat(Enum.take(inside, 1) ++ parts)
    %{file | inside: [module | inside], modules: [module | file.modules]}
  end

  defp enter({:schema, _, [table | _]}, %{inside: [module | _]} = file) when is_binary(table),
    do: %{file | schemas: [module | file.schemas]}

  defp enter({:alias, _, [{:__aliases__, _, parts}, [as: {:__aliases__, _, [name]}]]}, file),
    do: put_alias(file, name, parts)

  defp enter({:alias, _, [{:__aliases__, _, parts} | _]}, file),
    do: put_alias(file, List.last(parts), parts)

  # alias MyApp.{Post, User}
  defp enter({{:., _, [{:__aliases__, _, base}, :{}]}, _, items}, file) do
    names = for {:__aliases__, _, parts} <- items, do: base ++ parts
    Enum.reduce(names, file, &put_alias(&2, List.last(&1), &1))
  end

  defp enter({:__aliases__, _, parts}, file), do: put_name(file, parts)
  defp enter(_node, file), do: file

  defp leave({:defmodule, _, [{:__aliases__, _, _} | _]}, %{inside: [_ | outer]} = file),
    do: %{file | inside: outer}

  defp leave(_node, file), do: file

  defp put_alias(file, name, parts),
    do: put_name(%{file | aliases: Map.put(file.aliases, name, parts)}, parts)

  # What __MODULE__.Name stands for isn't in the source
  defp put_name(file, parts),
    do: if(Enum.all?(parts, &is_atom/1), do: %{file | names: [parts | file.names]}, else: file)

  defp full([first | rest] = parts, aliases) do
    case aliases do
      %{^first => [base | _] = known} when base != first -> Module.concat(known ++ rest)
      _ -> Module.concat(parts)
    end
  end

  defp saved(module), do: all_saved()[module]

  defp all_saved,
    do: if(File.regular?(@saved), do: @saved |> Code.eval_file() |> elem(0), else: %{})

  # Two GraphQL modules of one app can compile at once
  defp save!(module, schemas) do
    :global.trans({{ImmQL, @saved}, self()}, fn ->
      saved = all_saved()
      if saved[module] != schemas, do: saved |> Map.put(module, schemas) |> write!()
    end)
  end

  defp write!(saved) do
    File.mkdir_p!(Path.dirname(@saved))

    File.write!(@saved, """
    # The schemas ImmQL found for each GraphQL module's :apis. Written when it compiles: commit it.
    # A release without the source of the APIs is built from this file.
    #{inspect(saved, limit: :infinity, pretty: true)}
    """)
  end

  defp missing!(config) do
    raise ArgumentError,
          "ImmQL can't find the source of #{inspect(config.apis)} next to this app, and " <>
            "#{@saved} has no schemas for this module"
  end
end
