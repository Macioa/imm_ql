defmodule ImmQL.Query do
  @moduledoc "Turns the arguments of a list into an Ecto query, over exposed fields only."

  import Ecto.Query

  @doc "Adds the filter, sort, limit and offset to a query."
  def list(query, table, args, config) do
    with {:ok, query} <- filter(query, table, args[:filter] || %{}) do
      limit = min(args[:limit] || config.limit, config.max_limit)

      {:ok,
       query
       |> sort(table, args[:sort] || [])
       |> limit(^max(limit, 0))
       |> offset(^max(args[:offset] || 0, 0))}
    end
  end

  @doc "Narrows a query to the row with these key values."
  def by_key(query, %{schema: schema} = table, values) do
    key = for field <- schema.__schema__(:primary_key), do: {field, :eq, values[field]}
    where_all(limit(query, 1), table, key)
  end

  defp filter(query, table, filter) do
    conditions =
      for {field, comparisons} <- filter, {operator, value} <- comparisons || %{} do
        {field, operator, value}
      end

    where_all(query, table, conditions)
  end

  defp where_all(query, %{schema: schema, repo: repo}, conditions) do
    Enum.reduce_while(conditions, {:ok, query}, fn {field, operator, value}, {:ok, query} ->
      type = {repo.__adapter__(), schema.__schema__(:type, field)}

      case compare(operator, field, type, value) do
        {:ok, condition} -> {:cont, {:ok, where(query, ^condition)}}
        error -> {:halt, error}
      end
    end)
  end

  defp compare(:is_null, field, _type, true),
    do: {:ok, dynamic([row], is_nil(field(row, ^field)))}

  defp compare(:is_null, field, _type, false),
    do: {:ok, dynamic([row], not is_nil(field(row, ^field)))}

  defp compare(_operator, field, _type, nil), do: {:error, "#{field} can't be compared to null"}

  defp compare(:like, field, _type, value),
    do: {:ok, dynamic([row], like(field(row, ^field), ^value))}

  defp compare(:in, field, {adapter, type}, values) do
    with {:ok, values} <- cast({adapter, {:array, type}}, values, field),
         do: {:ok, dynamic([row], field(row, ^field) in ^values)}
  end

  defp compare(operator, field, type, value) do
    with {:ok, value} <- cast(type, value, field), do: {:ok, condition(operator, field, value)}
  end

  defp condition(:eq, field, value), do: dynamic([row], field(row, ^field) == ^value)
  defp condition(:ne, field, value), do: dynamic([row], field(row, ^field) != ^value)
  defp condition(:gt, field, value), do: dynamic([row], field(row, ^field) > ^value)
  defp condition(:gte, field, value), do: dynamic([row], field(row, ^field) >= ^value)
  defp condition(:lt, field, value), do: dynamic([row], field(row, ^field) < ^value)
  defp condition(:lte, field, value), do: dynamic([row], field(row, ^field) <= ^value)

  # Ecto takes any string for a :binary_id, and only the adapter knows it isn't one
  defp cast({adapter, type}, value, field) do
    with {:ok, value} when not is_nil(value) <- Ecto.Type.cast(type, value),
         {:ok, _} <- Ecto.Type.adapter_dump(adapter, type, value) do
      {:ok, value}
    else
      _ -> {:error, "#{field} is invalid"}
    end
  end

  # The key comes last, so pages stay in order when the sorted values are equal
  defp sort(query, table, sorts) do
    chosen = for sort <- sorts, {field, direction} <- sort, direction, do: {direction, field}
    key = table.schema.__schema__(:primary_key)
    order_by(query, ^(chosen ++ for(field <- key, do: {:asc, field})))
  end
end
