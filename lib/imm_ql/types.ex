defmodule ImmQL.Types do
  @moduledoc """
  Infers GraphQL types from Ecto types, and holds the two scalars GraphQL has no type for:
  `Json` for maps and embeds, `Base64` for binaries.
  """

  use Absinthe.Schema.Notation

  alias Absinthe.Blueprint.Input
  alias ImmQL.Lists

  @scalars %{
    id: :id,
    binary_id: :id,
    uuid: :id,
    integer: :integer,
    float: :float,
    boolean: :boolean,
    string: :string,
    binary: :base64,
    decimal: :decimal,
    date: :date,
    time: :time,
    time_usec: :time,
    naive_datetime: :naive_datetime,
    naive_datetime_usec: :naive_datetime,
    utc_datetime: :datetime,
    utc_datetime_usec: :datetime
  }

  @ordered [:integer, :float, :string, :decimal, :date, :time, :naive_datetime, :datetime]
  @filterable [:id, :boolean | @ordered]
  @reserved ~w(query mutation subscription sort_direction string id int integer float boolean
               decimal date time date_time datetime naive_date_time naive_datetime json base64)

  scalar :json, name: "Json", open_ended: true do
    serialize &__MODULE__.plain/1
    parse &{:ok, __MODULE__.parse_json(&1)}
  end

  scalar :base64, name: "Base64" do
    serialize &Base.encode64/1
    parse &__MODULE__.parse_base64/1
  end

  enum :sort_direction do
    value :asc
    value :desc
  end

  @doc "The GraphQL type of an Ecto type: a name, `{:list, type}` or `{:enum, values}`."
  def graphql({:parameterized, {Ecto.Enum, %{mappings: mappings}}}, _custom) do
    values = Keyword.keys(mappings)
    if enum?(values), do: {:enum, values}, else: :string
  end

  def graphql({:parameterized, {module, _}} = type, custom), do: custom(module, type, custom)
  def graphql({:array, type}, custom), do: {:list, graphql(type, custom)}
  def graphql(type, _custom) when is_map_key(@scalars, type), do: @scalars[type]
  def graphql(type, custom) when is_atom(type), do: custom(type, type, custom)
  def graphql(_type, _custom), do: :json

  # A custom type that names no known column type goes out as Json, which takes any value
  defp custom(module, type, custom) do
    with nil <- custom[module], do: Map.get(@scalars, Ecto.Type.type(type), :json)
  end

  defp enum?(values) do
    names = Enum.map(values, &(&1 |> Atom.to_string() |> String.upcase()))
    Enum.uniq(names) == names and Enum.all?(names, &(&1 =~ ~r/^[A-Z_][A-Z0-9_]*$/))
  end

  @doc "The comparisons a type can be filtered by."
  def comparisons({:enum, _}), do: [:eq, :ne, :in, :is_null]
  def comparisons(type) when type in [:id, :boolean], do: [:eq, :ne, :in, :is_null]
  def comparisons(:string), do: [:like | comparisons(:integer)]
  def comparisons(type) when type in @ordered, do: [:eq, :ne, :gt, :gte, :lt, :lte, :in, :is_null]

  @doc "Whether a field can be filtered and sorted by."
  def filterable?(%{virtual?: true}), do: false
  def filterable?(%{type: {:enum, _}}), do: true
  def filterable?(%{type: type}), do: type in @filterable

  @doc "Whether a type name is taken by GraphQL or ImmQL."
  def reserved?(name), do: Macro.underscore(name) in @reserved

  @doc false
  def parse_base64(%Input.String{value: value}), do: Base.decode64(value)
  def parse_base64(%Input.Null{}), do: {:ok, nil}
  def parse_base64(_), do: :error

  @doc false
  def parse_json(%Input.Null{}), do: nil
  def parse_json(%Input.List{items: items}), do: Enum.map(items, &parse_json(&1.normalized))

  def parse_json(%Input.Object{fields: fields}),
    do: Map.new(fields, &{&1.name, parse_json(&1.input_value.normalized)})

  def parse_json(%{value: value}), do: value

  @doc false
  # Embeds lose their secrets here, since the lists can't name fields inside an embed
  def plain(%module{} = struct) do
    cond do
      function_exported?(module, :__schema__, 1) ->
        kept = module.__schema__(:fields) -- Lists.secrets(module)
        struct |> Map.take(kept) |> plain()

      String.Chars.impl_for(struct) ->
        to_string(struct)

      true ->
        struct |> Map.from_struct() |> plain()
    end
  end

  def plain(map) when is_map(map),
    do: Map.new(map, fn {key, value} -> {to_string(key), plain(value)} end)

  def plain(list) when is_list(list), do: Enum.map(list, &plain/1)
  def plain(tuple) when is_tuple(tuple), do: tuple |> Tuple.to_list() |> plain()
  def plain(value), do: value
end
