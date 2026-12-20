defmodule ImmQL.ListsTest do
  use Demo.DataCase
  doctest ImmQL.Lists

  defp fails(message, opts \\ [], lists) do
    name = "Demo.Bad#{System.unique_integer([:positive])}"

    opts =
      Keyword.merge([otp_app: :imm_ql, repo: Demo.Repo, auth: false], opts) |> inspect()

    assert_raise ArgumentError, message, fn ->
      [{module, _}] =
        Code.compile_string("defmodule #{name} do\nuse ImmQL, #{opts}\n#{lists}\nend")

      module.list()
    end
  end

  test "only a whitelist: everything else is blacklisted" do
    assert Demo.White.list() == [
             posts: [:id, :title, :author],
             tags: [:name, :desc],
             users: [:email]
           ]
  end

  test "only a blacklist: everything else is whitelisted, except secrets nobody named" do
    list = Demo.Black.list()

    assert Keyword.keys(list) == [
             :calendar_dates,
             :comments,
             :labels,
             :notes,
             :posts,
             :posts_tags,
             :secrets,
             :tickets,
             :users
           ]

    assert list[:users] ==
             [:id, :email, :account_id, :role, :address_1, :address] ++
               [:inserted_at, :updated_at, :posts]

    refute :internal_notes in list[:posts]
    # tags is blacklisted, so the association to it is gone too
    refute :tags in list[:posts]
    assert :author in list[:posts]
    # users live in another repo than notes
    assert list[:notes] == [:id, :contents, :author_id]
  end

  test "both: a whitelist with exceptions" do
    list = Demo.Both.list()
    assert Keyword.keys(list) == [:posts, :users]
    assert :hashed_password in list[:users]
    assert :nickname in list[:users]
    refute :password in list[:users]
    refute :signature in list[:users]
    refute :internal_notes in list[:posts]
    refute :comments in list[:posts]
  end

  test "neither: all schemas are allowed, except secrets nobody named" do
    # The app has two schemas on one table, which only a list can settle
    fails(~r/several schemas/, "")

    list = Demo.Neither.list()
    assert Keyword.keys(list) == [:labels, :secrets]
    assert list[:labels] == [:id, :name, :secrets]
    assert list[:secrets] == [:id, :hint, :label_id, :label]
  end

  test "tokens are hidden until the whitelist names the field" do
    shown = [:id, :title, :account_id, :token_count, :inserted_at, :updated_at]
    assert Demo.Black.list()[:tickets] == shown
    assert Demo.Tickets.list() == [tickets: shown]
    assert Demo.TicketTokens.list() == [tickets: [:id, :token]]
  end

  test "a typo raises instead of exposing something" do
    fails(~r/no Ecto schema for :user$/, "blacklist [:user]")
    fails(~r/has no fields \[:pasword\]/, "whitelist [:tags]\nblacklist users: [:pasword]")
    fails(~r/no Ecto schema for :nope/, [operations: [nope: :all]], "whitelist [:tags]")
  end

  test "missing options and malformed lists raise" do
    fails(~r/nothing to query/, "whitelist []")
    fails(~r/needs the :auth option/, [auth: nil], "whitelist [:tags]")
    fails(~r/unknown ImmQL operations/, [operations: [:read]], "whitelist [:tags]")
    fails(~r/lists hold table names/, "whitelist tags: []")
    fails(~r/lists hold table names/, ~s(whitelist ["tags"]))
    fails(~r/several schemas/, "whitelist [:users]")
    fails(~r/nothing to query/, [operations: [:create]], "whitelist [:tags]")
    fails(~r/can't find the app/, [otp_app: :nope], "whitelist [:tags]")
  end

  test "an edited list applies without a restart" do
    compile = fn list ->
      Code.compile_string("""
      defmodule Demo.Edited do
        use ImmQL, otp_app: :imm_ql, repo: Demo.Repo, auth: false
        whitelist #{list}
      end
      """)
    end

    Code.put_compiler_option(:ignore_module_conflict, true)
    compile.("tags: [:name, :desc]")
    assert Demo.Edited |> apply(:list, []) == [tags: [:name, :desc]]
    compile.("tags: [:name]")
    assert Demo.Edited |> apply(:list, []) == [tags: [:name]]
    assert %{errors: _} = apply(Demo.Edited, :run, ["{ listTags { desc } }"])
  after
    Code.put_compiler_option(:ignore_module_conflict, false)
  end

  test "many first requests at once build one schema" do
    Demo.Both.rebuild()
    :persistent_term.erase({ImmQL, Demo.Both})
    results = 1..30 |> Task.async_stream(fn _ -> Demo.Both.run("{ listPosts { id } }") end)
    assert Enum.all?(results, &match?({:ok, %{data: %{"listPosts" => []}}}, &1))
  end

  test "builds at boot under a supervisor" do
    :persistent_term.erase({ImmQL, Demo.White})
    start_supervised!(Demo.White)
    assert :persistent_term.get({ImmQL, Demo.White}, nil)
  end
end
