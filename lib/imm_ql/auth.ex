defmodule ImmQL.Auth do
  @moduledoc """
  Connects any auth system. Implement it in your app and pass it as the `:auth` option.

  `authenticate/1` gets whatever the server passed to `run/2`: a conn, a header map, a token.
  The actor it returns is yours, and ImmQL only hands it back to the other two callbacks.

  `authorize/4` is asked before anything is returned or written:

  | action | last argument |
  |---|---|
  | `:get`, `:list` | the arguments, such as `%{id: "1"}` or `%{filter: ...}` |
  | `:create` | the input |
  | `:update`, `:delete` | the record |

  An association is asked for as the table it leads to, with an empty map: `:get` for a single
  record, `:list` for many.

  `scope/3` is optional, and narrows a query to the rows the actor may touch. It applies to
  every read, association, update and delete. A created or updated row has to be inside the scope
  too, or the write is rolled back.
  """

  @type actor :: term()
  @type action :: :get | :list | :create | :update | :delete

  @callback authenticate(request :: term()) :: {:ok, actor()} | {:error, reason :: term()}
  @callback authorize(actor(), action(), schema :: module(), record_or_params :: term()) ::
              :ok | {:error, reason :: term()}
  @callback scope(actor(), schema :: module(), Ecto.Queryable.t()) :: Ecto.Queryable.t()

  @optional_callbacks scope: 3

  @doc false
  def authorize(false, _actor, _action, _schema, _subject), do: :ok

  def authorize(auth, actor, action, schema, subject),
    do: auth.authorize(actor, action, schema, subject)

  @doc false
  def scope(auth, actor, schema),
    do: if(scoped?(auth), do: auth.scope(actor, schema, schema), else: schema)

  @doc false
  def scoped?(false), do: false
  def scoped?(auth), do: Code.ensure_loaded?(auth) and function_exported?(auth, :scope, 3)
end
