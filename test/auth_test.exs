defmodule ImmQL.AuthTest do
  use Demo.DataCase

  setup do
    mine = user(email: "mine", account_id: 1)
    theirs = user(email: "theirs", account_id: 2)

    %{
      mine: mine,
      my_post: post(mine, title: "mine", account_id: 1),
      their_post: post(theirs, title: "theirs", account_id: 2),
      # in my account, written by someone in theirs
      mixed: post(theirs, title: "mixed", account_id: 1)
    }
  end

  test "no actor, no answer" do
    assert Demo.Scoped.run("{ listPosts { id } }", nil) ==
             %{errors: [%{message: "unauthenticated", extensions: %{code: "UNAUTHENTICATED"}}]}

    refute_received {:authorize, _, _, _}
  end

  test "reads stay in scope, associations included" do
    query = "{ listPosts(sort: [{title: ASC}]) { title author { email } } }"

    assert data(Demo.Scoped, query, %{}, "account 1") == %{
             "listPosts" => [
               %{"title" => "mine", "author" => %{"email" => "mine"}},
               %{"title" => "mixed", "author" => nil}
             ]
           }

    assert length(data(Demo.Scoped, query, %{}, "root")["listPosts"]) == 3
    assert_received {:authorize, :list, Post, %{sort: [%{title: :asc}]}}
    assert_received {:authorize, :get, User, %{}}
  end

  test "an association asks for its own table, once per batch" do
    result = Demo.Scoped.run("{ listPosts { title comments { body } } }", "root")
    assert messages(result) == List.duplicate("comments are private", 3)
    assert Enum.all?(result.data["listPosts"], &(&1["title"] && &1["comments"] == nil))
    assert_received {:authorize, :list, Comment, %{}}
    refute_received {:authorize, :list, Comment, %{}}
  end

  test "another account's rows can't be read, changed or deleted", %{their_post: post} do
    assert data(Demo.Scoped, "{ getPost(id: \"#{post.id}\") { id } }", %{}, "account 1") ==
             %{"getPost" => nil}

    for mutation <- ["updatePost(id: $id, input: {title: \"x\"})", "deletePost(id: $id)"] do
      params = %{
        "query" => "mutation($id: ID!) { #{mutation} { id } }",
        "variables" => %{"id" => post.id}
      }

      assert messages(Demo.Scoped.run(params, "account 1")) == ["not found"]
    end

    assert Repo.get!(Post, post.id).title == "theirs"
  end

  test "a write can't put a row in another account", %{my_post: post} do
    count = Repo.aggregate(Post, :count)
    create = "mutation { createPost(input: {title: \"x\", accountId: 2}) { id } }"
    assert messages(Demo.Scoped.run(create, "account 1")) == ["not authorized"]
    assert Repo.aggregate(Post, :count) == count

    update = "mutation { updatePost(id: \"#{post.id}\", input: {accountId: 2}) { id } }"
    assert messages(Demo.Scoped.run(update, "account 1")) == ["not authorized"]
    assert Repo.get!(Post, post.id).account_id == 1

    create = "mutation { createPost(input: {title: \"x\", accountId: 1}) { title } }"
    assert data(Demo.Scoped, create, %{}, "account 1") == %{"createPost" => %{"title" => "x"}}
  end

  test "authorize sees the record of an update or delete", %{mine: mine} do
    post = post(mine, title: "keep")
    delete = "mutation { deletePost(id: \"#{post.id}\") { id } }"
    assert messages(Demo.Scoped.run(delete, "account 1")) == ["not allowed"]
    assert_received {:authorize, :delete, Post, %Post{title: "keep"}}
    assert Repo.get(Post, post.id)
  end
end
