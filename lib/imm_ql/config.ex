defmodule ImmQL.Config do
  @moduledoc """
  The options of `use ImmQL`.

    * `:otp_app` - required. The app, or list of apps, whose Ecto schemas can be exposed
    * `:apis` - the umbrella apps of your APIs: `[:my_app_web]`. Only the schemas their
      controllers use can be exposed, see `ImmQL.Apis`. A blank whitelist then counts as none
    * `:repo` - required. The Ecto repo
    * `:repos` - apps or tables kept in another repo: `[my_app_auth: MyApp.AuthRepo, notes:
      MyApp.DocsRepo]`. A table goes before its app
    * `:auth` - required. A module with the `ImmQL.Auth` callbacks, or `false` for no auth
    * `:operations` - `[:get, :list]` by default. `:all`, or any of `:get`, `:list`, `:create`,
      `:update` and `:delete`. Tables can differ: `[:get, :list, posts: :all]`
    * `:changesets` - the changeset function for writes, `:changeset` by default:
      `[users: :registration_changeset]`. One with three arguments gets the actor as the third
    * `:after_write` - a function that is told of each saved write: `&MyApp.Events.handle/3`. It
      gets the action (`:create`, `:update` or `:delete`), the record and the actor
    * `:types` - the GraphQL type of a custom Ecto type: `%{MyApp.Encrypted => :string}`
    * `:limit` - rows a list returns when the client gives no limit. 50 by default
    * `:max_limit` - the most rows a client can ask for. 500 by default
    * `:max_complexity` - refuses queries that ask for more fields than this. Off by default
    * `:adapter` - the Absinthe adapter that names things. camelCase by default
  """

  alias ImmQL.Lists

  @operations [:get, :list, :create, :update, :delete]

  # :schemas isn't an option. ImmQL.Apis fills it in.
  defstruct otp_app: nil,
            apis: [],
            schemas: nil,
            repo: nil,
            repos: [],
            auth: nil,
            operations: [:get, :list],
            changesets: [],
            after_write: nil,
            types: %{},
            limit: 50,
            max_limit: 500,
            max_complexity: nil,
            adapter: Absinthe.Adapter.LanguageConventions,
            whitelist: nil,
            blacklist: []

  @doc false
  def new!(opts, whitelist, blacklist) do
    for key <- [:otp_app, :repo, :auth], is_nil(opts[key]) do
      raise ArgumentError, "use ImmQL needs the #{inspect(key)} option"
    end

    config = struct!(__MODULE__, opts)
    apis = List.wrap(config.apis)
    check_after_write!(config.after_write)

    %{
      config
      | apis: apis,
        schemas: nil,
        operations: operations(config.operations),
        whitelist: if(whitelist != [], do: whitelist |> Lists.parse!() |> given(apis)),
        blacklist: Lists.parse!(blacklist)
    }
  end

  # `whitelist []` hides everything. With :apis both lists start out blank, which hides nothing.
  defp given([], [_ | _]), do: nil
  defp given(whitelist, _apis), do: whitelist

  # Kept in a module attribute, which can't hold an anonymous function
  defp check_after_write!(nil), do: :ok

  defp check_after_write!(fun) do
    if not (is_function(fun, 3) and Function.info(fun, :type) == {:type, :external}) do
      raise ArgumentError,
            "ImmQL's :after_write is a named function with three arguments, like " <>
              "&MyApp.Events.handle/3. Got: #{inspect(fun)}"
    end
  end

  # {the default operations, those of single tables}
  defp operations(:all), do: {@operations, []}

  defp operations(operations) when is_list(operations) do
    {tables, default} = Enum.split_with(operations, &is_tuple/1)
    {check!(default), for({table, allowed} <- tables, do: {table, check!(allowed)})}
  end

  defp check!(:all), do: @operations

  defp check!(operations) do
    case List.wrap(operations) -- @operations do
      [] -> List.wrap(operations)
      unknown -> raise ArgumentError, "unknown ImmQL operations: #{inspect(unknown)}"
    end
  end
end
