defmodule ImmQL.Lists do
  @moduledoc """
  The whitelist and blacklist rules.

    * Only a whitelist: everything else is blacklisted
    * Only a blacklist: everything else is whitelisted
    * Both: a whitelist with exceptions
    * Neither: all schemas are allowed

  Fields marked `redact: true` and virtual fields only appear when the whitelist names them.
  """

  @doc """
  Reads lists such as `[:posts, users: [:id, :email]]` into `{name, :all | fields}` entries.

      iex> ImmQL.Lists.parse!([[:posts, users: [:id]]])
      [posts: :all, users: [:id]]
  """
  def parse!(lists) do
    lists |> Enum.reverse() |> Enum.flat_map(&List.wrap/1) |> Enum.map(&entry!/1)
  end

  defp entry!({name, [_ | _] = fields}) when is_atom(name) do
    if Enum.all?(fields, &is_atom/1), do: {name, fields}, else: invalid!({name, fields})
  end

  defp entry!(name) when is_atom(name) and not is_nil(name), do: {name, :all}
  defp entry!(other), do: invalid!(other)

  defp invalid!(entry) do
    raise ArgumentError,
          "ImmQL lists hold table names and fields, like [:posts, users: [:id]]. " <>
            "Got: #{inspect(entry)}"
  end

  @doc "Whether a table is exposed at all. `names` are the names it goes by."
  def table?(whitelist, blacklist, names) do
    (is_nil(whitelist) or find(whitelist, names) != []) and :all not in find(blacklist, names)
  end

  @doc "Whether a field is exposed. A `guarded?` field has to be whitelisted by name."
  def field?(whitelist, blacklist, names, field, guarded?) do
    whites = if whitelist, do: find(whitelist, names), else: [:all]

    (named?(whites, field) or (:all in whites and not guarded?)) and
      not named?(find(blacklist, names), field)
  end

  defp find(list, names), do: for({name, fields} <- list, name in names, do: fields)
  defp named?(entries, field), do: Enum.any?(entries, &(is_list(&1) and field in &1))
end
