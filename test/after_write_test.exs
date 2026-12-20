defmodule ImmQL.AfterWriteTest do
  use Demo.DataCase

  import ExUnit.CaptureLog

  @me %{"authorization" => "account 1"}

  defp create(title) do
    query = "mutation($t: String) { createPost(input: {title: $t, accountId: 1}) { id title } }"
    data(Demo.Told, query, %{"t" => title}, @me)["createPost"]
  end

  test "is told of each saved write, with the whole record and the actor" do
    %{"id" => id} = create("one")
    assert_received {:written, :create, %Post{id: ^id, title: "one"}, 1}

    data(
      Demo.Told,
      ~s|mutation { updatePost(id: "#{id}", input: {title: "two"}) { id } }|,
      %{},
      @me
    )

    assert_received {:written, :update, %Post{id: ^id, title: "two"}, 1}

    data(Demo.Told, ~s|mutation { deletePost(id: "#{id}") { id } }|, %{}, @me)
    assert_received {:written, :delete, %Post{id: ^id}, 1}
  end

  test "isn't told of reads, refused writes or rolled back ones" do
    post = post(nil, account_id: 2)

    data(Demo.Told, "{ listPosts { id } }", %{}, @me)

    for mutation <- [
          "createPost(input: {title: null})",
          "createPost(input: {title: \"x\", accountId: 2})",
          "updatePost(id: \"#{post.id}\", input: {title: \"x\"})",
          "deletePost(id: \"#{post.id}\")"
        ],
        do: assert(%{errors: [_]} = Demo.Told.run("mutation { #{mutation} { id } }", @me))

    refute_received {:written, _, _, _}
    assert Repo.aggregate(Post, :count) == 1
  end

  test "its own failure is logged, and the write still answers" do
    for title <- ["raise", "exit"] do
      log = capture_log(fn -> assert %{"title" => ^title} = create(title) end)
      assert log =~ ~r/no.listener/
    end

    assert Repo.aggregate(Post, :count) == 2
  end

  test "has to be a named function with three arguments" do
    for bad <- [&String.length/1, fn _, _, _ -> :ok end, Demo.Events] do
      options = [otp_app: :imm_ql, repo: Repo, auth: false, after_write: bad]
      assert_raise ArgumentError, ~r/:after_write/, fn -> ImmQL.Config.new!(options, [], []) end
    end
  end
end
