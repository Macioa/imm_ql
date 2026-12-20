# A small app shaped like the ones the library will meet: binary ids, secrets, tenants, two repos
# SQLite by default, or the Postgres server of IMM_QL_POSTGRES
defmodule Demo do
  def postgres, do: System.get_env("IMM_QL_POSTGRES")
  def adapter, do: if(postgres(), do: Ecto.Adapters.Postgres, else: Ecto.Adapters.SQLite3)
end

defmodule Demo.Repo do
  use Ecto.Repo, otp_app: :imm_ql, adapter: Demo.adapter()
end

defmodule Demo.DocsRepo do
  use Ecto.Repo, otp_app: :imm_ql, adapter: Demo.adapter()
end

# Stores text, and names a column type Ecto doesn't know
defmodule Demo.Embedded do
  use Ecto.ParameterizedType
  def init(_), do: %{}
  def type(_), do: :embedded
  def cast(value, _), do: {:ok, value}
  def load(value, _, _), do: {:ok, value}
  def dump(value, _, _), do: {:ok, value}
end

defmodule Demo.Address do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key false
  embedded_schema do
    field :city, :string
    field :door_code, :string, redact: true
    field :access_token, :string
  end

  def changeset(address, attrs),
    do: address |> cast(attrs, [:city, :door_code]) |> validate_required([:city])
end

defmodule Demo.Accounts.User do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "users" do
    field :email, :string
    field :hashed_password, :string, redact: true
    field :password, :string, virtual: true, redact: true
    field :nickname, :string, virtual: true
    field :account_id, :integer
    field :role, Ecto.Enum, values: [:member, :admin], default: :member
    field :address_1, :string
    field :signature, :binary
    embeds_one :address, Demo.Address, on_replace: :update
    has_many :posts, Demo.Blog.Post, foreign_key: :author_id
    has_many :comments, through: [:posts, :comments]
    timestamps(type: :utc_datetime)
  end

  def changeset(user, attrs) do
    user
    |> cast(attrs, [:email, :hashed_password, :account_id, :role, :address_1, :signature])
    |> cast_embed(:address)
    |> validate_required([:email, :hashed_password])
  end

  def open_changeset(user, attrs) do
    user
    |> cast(attrs, [:email, :account_id, :role, :address_1, :signature])
    |> cast_embed(:address)
    |> validate_length(:email, min: 3)
  end
end

defmodule Demo.Blog.Post do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "posts" do
    field :title, :string
    field :internal_notes, :string
    field :views, :integer, default: 0
    field :price, :decimal
    field :published_on, :date
    field :labels, {:array, :string}
    field :meta, :map
    field :account_id, :integer
    belongs_to :author, Demo.Accounts.User
    has_many :comments, Demo.Blog.Comment

    many_to_many :tags, Demo.Blog.Tag,
      join_through: "posts_tags",
      join_keys: [post_id: :id, tag_name: :name]
  end

  def changeset(post, attrs) do
    post
    |> cast(
      attrs,
      [:title, :internal_notes, :views, :price, :published_on, :labels, :meta] ++
        [:account_id, :author_id]
    )
    |> validate_required([:title])
    |> validate_length(:title, max: 20)
  end
end

defmodule Demo.Blog.Comment do
  use Ecto.Schema

  schema "comments" do
    field :body, :string
    belongs_to :post, Demo.Blog.Post, type: :binary_id
  end
end

defmodule Demo.Blog.Tag do
  use Ecto.Schema

  @primary_key {:name, :string, autogenerate: false}
  schema "tags" do
    field :desc, :string
  end
end

defmodule Demo.Blog.PostTag do
  use Ecto.Schema

  @primary_key false
  schema "posts_tags" do
    field :post_id, :binary_id, primary_key: true
    field :tag_name, :string, primary_key: true
  end
end

defmodule Demo.Docs.Note do
  use Ecto.Schema
  import Ecto.Changeset

  schema "notes" do
    field :contents, Demo.Embedded
    belongs_to :author, Demo.Accounts.User, type: :binary_id
  end

  def changeset(note, attrs), do: cast(note, attrs, [:contents, :author_id])
end

# No key, and a name GraphQL has taken
defmodule Demo.Date do
  use Ecto.Schema

  @primary_key false
  schema "calendar_dates" do
    field :day, :date
    field :holiday, :boolean
  end
end

# Shaped like what Phoenix generates: tokens nobody marked, and a changeset that takes the scope
defmodule Demo.Ticket do
  use Ecto.Schema
  import Ecto.Changeset

  schema "tickets" do
    field :title, :string
    field :account_id, :integer
    field :token, :string
    field :reset_token_hash, :string
    field :token_count, :integer
    timestamps(type: :utc_datetime)
  end

  def changeset(ticket, attrs, account) do
    ticket
    |> cast(attrs, [:title, :token])
    |> validate_required([:title])
    |> put_change(:account_id, account)
  end
end

# A second schema on the users table, as generated auth apps have
defmodule Demo.Legacy.User do
  use Ecto.Schema

  schema "users" do
    field :email, :string
  end
end

defmodule Demo.Migration do
  use Ecto.Migration

  def change do
    create table(:users, primary_key: false) do
      add(:id, :binary_id, primary_key: true)
      add(:email, :string)
      add(:hashed_password, :string)
      add(:account_id, :integer)
      add(:role, :string)
      add(:address_1, :string)
      add(:signature, :binary)
      add(:address, :map)
      timestamps(type: :utc_datetime)
    end

    create table(:posts, primary_key: false) do
      add(:id, :binary_id, primary_key: true)
      add(:title, :string)
      add(:internal_notes, :string)
      add(:views, :integer)
      add(:price, :decimal)
      add(:published_on, :date)
      add(:labels, {:array, :string})
      add(:meta, :map)
      add(:account_id, :integer)
      add(:author_id, references(:users, type: :binary_id))
    end

    create table(:comments) do
      add(:body, :string)
      add(:post_id, references(:posts, type: :binary_id))
    end

    create table(:tags, primary_key: false) do
      add(:name, :string, primary_key: true)
      add(:desc, :string)
    end

    create table(:posts_tags, primary_key: false) do
      add(:post_id, references(:posts, type: :binary_id))
      add(:tag_name, :string)
    end

    create table(:calendar_dates, primary_key: false) do
      add(:day, :date)
      add(:holiday, :boolean)
    end

    create table(:tickets) do
      add(:title, :string)
      add(:account_id, :integer)
      add(:token, :string)
      add(:reset_token_hash, :string)
      add(:token_count, :integer)
      timestamps(type: :utc_datetime)
    end

    create table(:notes) do
      add(:contents, :text)
      add(:author_id, :binary_id)
    end
  end
end
