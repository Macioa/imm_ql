defmodule ImmQL.Resolver do
  @moduledoc """
  The one resolver behind every query, mutation and association. It asks the auth module first,
  then reads or writes through the table's repo.

  An exception only fails the field it came from. One with a `plug_status` from 400 to 499 is
  meant for clients, so they get its message. Any other is logged in full, and the client is only
  told that something went wrong.
  """

  @behaviour Absinthe.Middleware

  import Absinthe.Resolution.Helpers, only: [on_load: 2]

  require Logger

  alias ImmQL.{Auth, Query}

  @doc false
  # Associations load in batches. They run in the caller's process, so a dynamic repo or an open
  # transaction still applies.
  def context(%{config: config, tables: tables}, actor) do
    immql = %{config: config, tables: Map.new(tables, &{&1.name, &1}), actor: actor}
    source = Dataloader.KV.new(&load(immql, &1, &2), async?: false)
    loader = Dataloader.new(get_policy: :tuples) |> Dataloader.add_source(ImmQL, source)
    %{immql: immql, loader: loader}
  end

  @impl true
  def call(resolution, {:assoc, table, assoc}) do
    Absinthe.Resolution.call(resolution, fn parent, _args, %{context: %{loader: loader}} ->
      loader
      |> Dataloader.load(ImmQL, {table, assoc}, parent)
      |> on_load(&(&1 |> Dataloader.get(ImmQL, {table, assoc}, parent) |> loaded()))
    end)
  end

  def call(resolution, {operation, table}) do
    Absinthe.Resolution.call(resolution, fn _parent, args, %{context: %{immql: immql}} ->
      guarded(fn ->
        operation |> run(immql.tables[table], args, immql) |> tell(operation, immql)
      end)
    end)
  end

  defp guarded(fun) do
    fun.()
  rescue
    exception ->
      if for_client?(exception) do
        {:error, Exception.message(exception)}
      else
        log(:error, exception, __STACKTRACE__)
        {:error, "something went wrong"}
      end
  end

  # Only the field counts. Plug.Exception also gives a status to Ecto's own errors, and those
  # have the whole query in their message.
  defp for_client?(%{plug_status: status}), do: Plug.Conn.Status.code(status) in 400..499
  defp for_client?(_exception), do: false

  defp log(kind, reason, stacktrace) do
    Logger.error(fn -> "ImmQL: " <> Exception.format(kind, reason, stacktrace) end,
      crash_reason: {reason, stacktrace}
    )
  end

  # The row is saved by now, so a failing :after_write can't fail the write
  defp tell({:ok, record} = result, action, %{config: %{after_write: fun}, actor: actor})
       when action in [:create, :update, :delete] and not is_nil(fun) do
    try do
      fun.(action, record, actor)
    catch
      kind, reason -> log(kind, reason, __STACKTRACE__)
    end

    result
  end

  defp tell(result, _action, _immql), do: result

  defp run(:list, table, args, immql) do
    with :ok <- authorize(immql, :list, table, args),
         {:ok, query} <- Query.list(scope(immql, table), table, args, immql.config),
         do: {:ok, table.repo.all(query)}
  end

  defp run(:get, table, args, immql) do
    with :ok <- authorize(immql, :get, table, args),
         {:ok, query} <- Query.by_key(scope(immql, table), table, args),
         do: {:ok, table.repo.one(query)}
  end

  defp run(:create, table, %{input: input}, immql) do
    with :ok <- authorize(immql, :create, table, input),
         do: save(:insert, struct(table.schema), input, table, immql)
  end

  defp run(:update, table, %{input: input} = args, immql) do
    with {:ok, record} <- find(:update, table, args, immql),
         do: save(:update, record, input, table, immql)
  end

  defp run(:delete, table, args, immql) do
    with {:ok, record} <- find(:delete, table, args, immql),
         do: write(fn -> table.repo.delete(record) end, table, immql)
  end

  defp find(action, table, args, immql) do
    with {:ok, query} <- Query.by_key(scope(immql, table), table, args),
         %{} = record <- table.repo.one(query) || {:error, "not found"},
         :ok <- authorize(immql, action, table, record),
         do: {:ok, record}
  end

  defp save(action, record, input, %{repo: repo} = table, immql) do
    params = Map.new(input, fn {field, value} -> {Atom.to_string(field), value} end)
    changeset = changeset(table, record, params, immql.actor)

    write(
      fn ->
        repo.transaction(fn ->
          with {:ok, saved} <- apply(repo, action, [changeset]),
               :ok <- in_scope(saved, table, immql) do
            saved
          else
            {:error, reason} -> repo.rollback(reason)
          end
        end)
      end,
      table,
      immql
    )
  end

  defp changeset(%{schema: schema, changeset: {name, 2}}, record, params, _actor),
    do: apply(schema, name, [record, params])

  defp changeset(%{schema: schema, changeset: {name, 3}}, record, params, actor),
    do: apply(schema, name, [record, params, actor])

  # Without this an actor could write a row into a scope that isn't theirs
  defp in_scope(saved, %{schema: schema, repo: repo} = table, immql) do
    if Auth.scoped?(immql.config.auth) do
      key = Map.take(saved, schema.__schema__(:primary_key))
      {:ok, query} = Query.by_key(scope(immql, table), table, key)
      if key != %{} and repo.one(query), do: :ok, else: {:error, "not authorized"}
    else
      :ok
    end
  end

  defp write(fun, table, immql) do
    case fun.() do
      {:error, %Ecto.Changeset{} = changeset} -> {:error, errors(changeset, table, immql)}
      result -> result
    end
  rescue
    Ecto.ConstraintError -> {:error, "breaks a constraint of the database"}
    Ecto.StaleEntryError -> {:error, "not found"}
  end

  defp errors(changeset, table, immql) do
    shown = Enum.map(table.fields, & &1.name)

    for {field, messages} <- Ecto.Changeset.traverse_errors(changeset, &translate/1),
        message <- List.wrap(messages),
        do: error(field, message, field in shown, immql.config.adapter)
  end

  defp error(field, message, true, adapter) do
    name = adapter.to_external_name(Atom.to_string(field), :field)
    text = if is_binary(message), do: message, else: "is invalid"
    [message: "#{name} #{text}", extensions: %{field: name}]
  end

  # A field the lists hide isn't named in an error either
  defp error(_field, _message, false, _adapter),
    do: [message: "a field that isn't exposed is invalid"]

  defp translate({message, opts}) do
    Regex.replace(~r/%{(\w+)}/, message, fn whole, key ->
      Enum.find_value(opts, whole, fn {name, value} -> to_string(name) == key && show(value) end)
    end)
  end

  defp show(value) when is_binary(value) or is_number(value) or is_atom(value),
    do: to_string(value)

  defp show(value), do: inspect(value)

  defp load(immql, {table, name}, parents) do
    table = immql.tables[table]
    parents = Enum.to_list(parents)
    assoc = Enum.find(table.assocs, &(&1.name == name))
    target = immql.tables[assoc.table]

    result =
      guarded(fn ->
        with :ok <- authorize(immql, if(assoc.many?, do: :list, else: :get), target, %{}) do
          query = Ecto.Queryable.to_query(scope(immql, target))
          {:ok, table.repo.preload(parents, [{name, query}], force: true)}
        end
      end)

    case result do
      {:ok, rows} ->
        parents |> Enum.zip_with(rows, &{&1, {:ok, Map.fetch!(&2, name)}}) |> Map.new()

      {:error, message} ->
        Map.new(parents, &{&1, {:error, {:shown, message}}})
    end
  end

  defp loaded({:error, {:shown, message}}), do: {:error, message}
  defp loaded({:ok, value}), do: {:ok, value}

  defp loaded({:error, reason}),
    do: raise("ImmQL couldn't load an association: #{inspect(reason)}")

  defp scope(immql, table), do: Auth.scope(immql.config.auth, immql.actor, table.schema)

  defp authorize(immql, action, table, subject) do
    case Auth.authorize(immql.config.auth, immql.actor, action, table.schema, subject) do
      :ok -> :ok
      {:error, reason} -> {:error, message(reason)}
    end
  end

  @doc false
  def message(reason) when is_binary(reason), do: reason
  def message(reason) when is_atom(reason), do: reason |> to_string() |> String.replace("_", " ")
  def message(_reason), do: "not authorized"
end
