defmodule ImmQL do
  @moduledoc """
  An unopinionated Auto-GraphQL lib for Ecto with whitelist/blacklist control. Works with any
  elixir server.

      defmodule MyApp.GraphQL do
        use ImmQL, otp_app: :my_app, repo: MyApp.Repo, auth: MyApp.GraphQLAuth

        whitelist [:posts, users: [:id, :email]]
        blacklist posts: [:internal_notes]
      end

  The module gets:

    * `run/2` - takes GraphQL params and the server's request, returns a plain map
    * `list/0` - the tables and fields that are exposed, in the same format as the lists
    * `rebuild/0` - builds the GraphQL schema again after the Ecto schemas changed
    * `child_spec/1` - builds at boot when placed in a supervisor

  See the options in `ImmQL.Config`.
  """

  alias ImmQL.{Catalog, Resolver, Schema}

  defmacro __using__(opts) do
    quote do
      import ImmQL, only: [whitelist: 1, blacklist: 1]
      Module.register_attribute(__MODULE__, :immql_whitelist, accumulate: true)
      Module.register_attribute(__MODULE__, :immql_blacklist, accumulate: true)
      @immql_opts unquote(opts)
      @before_compile ImmQL
    end
  end

  @doc "Names the tables and fields to expose. A bare table name exposes all of its fields."
  defmacro whitelist(tables), do: quote(do: @immql_whitelist(unquote(tables)))

  @doc "Names the tables and fields to hide. A bare table name hides the whole table."
  defmacro blacklist(tables), do: quote(do: @immql_blacklist(unquote(tables)))

  defmacro __before_compile__(_env) do
    quote do
      @immql_config @immql_opts
                    |> ImmQL.Config.new!(@immql_whitelist, @immql_blacklist)
                    |> ImmQL.Apis.detect!(__MODULE__)

      @doc false
      def __immql__, do: @immql_config

      @doc false
      def __mix_recompile__?, do: ImmQL.Apis.changed?(@immql_config, __MODULE__)

      @doc "Runs a GraphQL request and returns a plain map, ready to encode as JSON."
      def run(params, request \\ nil), do: ImmQL.run(__MODULE__, params, request)

      @doc "Lists the exposed tables and fields."
      def list, do: ImmQL.list(__MODULE__)

      @doc "Builds the GraphQL schema again."
      def rebuild, do: ImmQL.rebuild(__MODULE__)

      @doc "Builds the GraphQL schema at boot."
      def child_spec(_opts), do: %{id: __MODULE__, start: {ImmQL, :start_link, [__MODULE__]}}
    end
  end

  @doc """
  Runs `params` against the GraphQL module.

  `params` is the decoded request body (`"query"`, `"variables"`, `"operationName"`) or just a
  query string. `request` is whatever the server has, and goes to the auth module untouched.
  """
  def run(module, query, request) when is_binary(query),
    do: run(module, %{"query" => query}, request)

  def run(module, %{"query" => query} = params, request) when is_binary(query) do
    %{config: config} = built = built(module)

    with {:ok, variables} <- variables(params["variables"]),
         {:ok, actor} <- authenticate(config.auth, request) do
      options = [
        context: Resolver.context(built, actor),
        variables: variables,
        operation_name: params["operationName"],
        adapter: config.adapter
      ]

      case execute(query, built, options ++ complexity(config.max_complexity)) do
        {:ok, result} -> result
        {:error, message} -> error(message, "BAD_REQUEST")
      end
    end
  end

  def run(_module, _params, _request), do: error("query is missing", "BAD_REQUEST")

  @doc "The exposed tables and fields of a GraphQL module."
  def list(module) do
    for table <- built(module).tables, do: {table.name, Catalog.names(table)}
  end

  @doc false
  def start_link(module) do
    built(module)
    :ignore
  end

  @doc false
  def rebuild(module) do
    :persistent_term.erase({ImmQL, module})
    built(module)
    :ok
  end

  @doc false
  # The version changes when the lists or options do, so an edited blacklist applies at once
  def built(module) do
    version = module.module_info(:md5)

    case :persistent_term.get({ImmQL, module}, nil) do
      {^version, built} -> built
      _ -> :global.trans({{ImmQL, module}, self()}, fn -> build(module, version) end, [node()])
    end
  end

  # Another process may have finished the build while this one waited
  defp build(module, version) do
    case :persistent_term.get({ImmQL, module}, nil) do
      {^version, built} ->
        built

      _ ->
        config = module.__immql__()
        tables = Catalog.tables(config)
        schema = schema(module, tables, config)
        built = %{config: config, tables: tables, schema: schema}
        :persistent_term.put({ImmQL, module}, {version, built})
        built
    end
  end

  # An API without schemas yet is no mistake, so the server still starts
  defp schema(_module, _tables, %{schemas: []}), do: nil

  defp schema(module, tables, config),
    do: Schema.create(Module.concat(module, ImmQLSchema), tables, config)

  defp execute(_query, %{schema: nil}, _options),
    do: {:error, "there is nothing to query yet: the APIs use no schemas"}

  defp execute(query, %{schema: schema}, options), do: Absinthe.run(query, schema, options)

  defp authenticate(false, _request), do: {:ok, nil}

  defp authenticate(auth, request) do
    case auth.authenticate(request) do
      {:ok, actor} -> {:ok, actor}
      {:error, reason} -> error(Resolver.message(reason), "UNAUTHENTICATED")
    end
  end

  defp variables(nil), do: {:ok, %{}}
  defp variables(variables) when is_map(variables), do: {:ok, variables}
  defp variables(_), do: error("variables must be an object", "BAD_REQUEST")

  defp complexity(nil), do: []
  defp complexity(max), do: [analyze_complexity: true, max_complexity: max]

  defp error(message, code), do: %{errors: [%{message: message, extensions: %{code: code}}]}
end
