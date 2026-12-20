# Listed under an app of its own, since Demo has a table only a list can settle
defmodule Neither.Label do
  use Ecto.Schema

  schema "labels" do
    field :name, :string
    has_many :secrets, Neither.Secret
  end
end

defmodule Neither.Secret do
  use Ecto.Schema

  schema "secrets" do
    field :hint, :string
    field :value, :string, redact: true
    field :plain, :string, virtual: true
    belongs_to :label, Neither.Label
  end
end

defmodule Demo.Neither do
  use ImmQL, otp_app: :neither, repo: Demo.Repo, auth: false
end

defmodule Demo.AppRepos do
  use ImmQL,
    otp_app: :neither,
    repo: Demo.Repo,
    repos: [neither: Demo.DocsRepo, secrets: Demo.Repo],
    auth: false
end
