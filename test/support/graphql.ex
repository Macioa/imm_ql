# The actor is an account id, or :root. Every call is sent to the test process.
defmodule Demo.Auth do
  @behaviour ImmQL.Auth
  import Ecto.Query

  def authenticate(%Plug.Conn{} = conn),
    do: conn |> Plug.Conn.get_req_header("authorization") |> List.first() |> authenticate()

  def authenticate(%{"authorization" => token}), do: authenticate(token)
  def authenticate("account " <> id), do: {:ok, String.to_integer(id)}
  def authenticate("root"), do: {:ok, :root}
  def authenticate(_), do: {:error, :unauthenticated}

  def authorize(actor, action, schema, subject) do
    send(self(), {:authorize, action, schema, subject})
    decide(actor, action, schema, subject)
  end

  defp decide(_, _, Demo.Blog.Comment, _), do: {:error, "comments are private"}
  defp decide(_, :delete, _, %{title: "keep"}), do: {:error, :not_allowed}
  defp decide(_, _, _, _), do: :ok

  def scope(account, schema, query) when is_integer(account) and schema != Demo.Blog.Tag,
    do: where(query, account_id: ^account)

  def scope(_, _, query), do: query
end

defmodule Demo.White do
  use ImmQL, otp_app: :imm_ql, repo: Demo.Repo, auth: false
  whitelist [:tags, {Demo.Accounts.User, [:email]}, posts: [:id, :title, :author]]
end

defmodule Demo.Black do
  use ImmQL, otp_app: :imm_ql, repo: Demo.Repo, repos: [notes: Demo.DocsRepo], auth: false
  blacklist [Demo.Legacy.User, :tags, users: [:signature], posts: [:internal_notes]]
end

defmodule Demo.Both do
  use ImmQL, otp_app: :imm_ql, repo: Demo.Repo, auth: false
  whitelist [Demo.Accounts.User, :posts, :comments]
  whitelist [{Demo.Accounts.User, [:hashed_password, :nickname]}]
  blacklist [:comments, posts: [:internal_notes], users: [:signature]]
end

defmodule Demo.Writes do
  use ImmQL,
    otp_app: :imm_ql,
    repo: Demo.Repo,
    repos: [notes: Demo.DocsRepo],
    auth: false,
    operations: [:get, :list, posts: :all, users: [:get, :list, :create, :update], notes: :all],
    changesets: [users: :open_changeset]

  blacklist [Demo.Legacy.User, posts: [:internal_notes]]
end

defmodule Demo.Strict do
  use ImmQL, otp_app: :imm_ql, repo: Demo.Repo, auth: false, operations: :all, max_complexity: 4
  whitelist [Demo.Accounts.User]
end

defmodule Demo.Snake do
  use ImmQL,
    otp_app: :imm_ql,
    repo: Demo.Repo,
    auth: false,
    adapter: Absinthe.Adapter.Passthrough

  whitelist [Demo.Accounts.User]
end

defmodule Demo.Tickets do
  use ImmQL, otp_app: :imm_ql, repo: Demo.Repo, auth: Demo.Auth, operations: :all
  whitelist [:tickets]
end

defmodule Demo.TicketTokens do
  use ImmQL, otp_app: :imm_ql, repo: Demo.Repo, auth: false, operations: :all
  whitelist tickets: [:id, :token]
end

defmodule Demo.Scoped do
  use ImmQL, otp_app: :imm_ql, repo: Demo.Repo, auth: Demo.Auth, operations: :all
  whitelist [Demo.Accounts.User, :posts, :comments, :tags]
end

# Sends what it is told to the test process. Titles make it fail.
defmodule Demo.Events do
  def handle(action, record, actor) do
    send(self(), {:written, action, record, actor})

    case record do
      %{title: "raise"} -> raise "no listener"
      %{title: "exit"} -> exit(:no_listener)
      _ -> :ok
    end
  end
end

defmodule Demo.Told do
  use ImmQL,
    otp_app: :imm_ql,
    repo: Demo.Repo,
    auth: Demo.Auth,
    operations: :all,
    after_write: &Demo.Events.handle/3

  whitelist [:posts]
end

defmodule Demo.Refused do
  defexception message: "pick an account first", plug_status: :bad_request
end

# Raises the way an app's own code can: from the auth module, and from the database
defmodule Demo.RaisingAuth do
  @behaviour ImmQL.Auth
  import Ecto.Query

  def authenticate(actor), do: {:ok, actor}

  def authorize(_, :list, Demo.Blog.Comment, _), do: raise(Demo.Refused)
  def authorize(_, _, Demo.Blog.Tag, _), do: raise(Demo.Refused)
  def authorize(_, _, _, _), do: :ok

  def scope(_, Demo.Accounts.User, query), do: where(query, fragment("no_such_column = 1"))
  def scope(_, _, query), do: query
end

defmodule Demo.Raising do
  use ImmQL,
    otp_app: :imm_ql,
    repo: Demo.Repo,
    auth: Demo.RaisingAuth,
    operations: :all,
    changesets: [users: :open_changeset]

  whitelist [Demo.Accounts.User, :posts, :comments, :tags]
end
