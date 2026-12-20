defmodule ImmQL.QueryTest do
  use Demo.DataCase

  test "hidden fields can't be read, filtered, sorted or written" do
    for query <- [
          "{ listUsers { hashedPassword } }",
          "{ listUsers { signature } }",
          "{ listUsers(filter: {hashedPassword: {like: \"H%\"}}) { id } }",
          "{ listUsers(sort: [{hashedPassword: ASC}]) { id } }",
          "{ listPosts { internalNotes } }",
          "{ listPosts { tags { name } } }",
          "{ listTags { name } }",
          "{ listUsers { comments { id } } }",
          "mutation { createPost(input: {title: \"x\"}) { id } }"
        ] do
      assert %{errors: [_ | _]} = result = Demo.Black.run(query)
      refute result[:data], query
    end

    assert %{errors: [_ | _]} =
             Demo.Writes.run("mutation { createPost(input: {internalNotes: \"x\"}) { id } }")
  end

  test "introspection doesn't name what is hidden" do
    data =
      data(Demo.Black, "{ __schema { types { name fields { name } inputFields { name } } } }")

    text = inspect(data, limit: :infinity, printable_limit: :infinity)

    # the parts ImmQL builds the schema from stay out of sight too
    refute text =~ ~r/queries|mutations/i

    for hidden <- ~w(hashedPassword hashed_password signature internalNotes "Tag" password),
        do: refute(text =~ hidden, hidden)
  end

  test "every Ecto type goes out" do
    author =
      user(
        address_1: "Main 1",
        address: %Demo.Address{city: "Oslo", door_code: "99", access_token: "T"}
      )

    post =
      post(author,
        price: Decimal.new("9.50"),
        published_on: ~D[2026-01-02],
        labels: ["a", "b"],
        meta: %{"a" => [1, %{"b" => nil}]}
      )

    assert %{
             "getPost" => %{
               "title" => "Hello",
               "price" => "9.5" <> _,
               "publishedOn" => "2026-01-02",
               "labels" => ["a", "b"],
               "meta" => %{"a" => [1, %{"b" => nil}]},
               "author" => %{
                 "role" => "MEMBER",
                 "address1" => "Main 1",
                 "insertedAt" => inserted_at,
                 # door_code is redacted inside the embed, and access_token is a token
                 "address" => %{"city" => "Oslo"} = address
               }
             }
           } =
             data(
               Demo.Black,
               "query($id: ID!) { getPost(id: $id) { title price publishedOn labels meta " <>
                 "author { role address1 insertedAt address } } }",
               %{"id" => post.id}
             )

    assert Map.keys(address) == ["city"]
    assert {:ok, _, 0} = DateTime.from_iso8601(inserted_at)
  end

  test "tables without a key list, and a taken type name falls back to the table" do
    Repo.insert!(%Demo.Date{day: ~D[2026-05-17], holiday: true})

    assert %{
             "listCalendarDates" => [
               %{"day" => "2026-05-17", "holiday" => true, "__typename" => "CalendarDates"}
             ]
           } = data(Demo.Black, "{ listCalendarDates { day holiday __typename } }")

    assert %{errors: _} = Demo.Black.run("{ getCalendarDates { day } }")
  end

  test "filters, sorts and pages" do
    author = user()
    for views <- 1..5, do: post(author, title: "p#{views}", views: views)

    titles = fn args ->
      for post <- data(Demo.Black, "{ listPosts(#{args}) { title } }")["listPosts"],
          do: post["title"]
    end

    assert titles.("filter: {views: {gt: 1, lte: 3}}, sort: [{views: DESC}]") == ["p3", "p2"]

    assert titles.("filter: {title: {in: [\"p1\", \"p5\"]}}, sort: [{title: ASC}]") == [
             "p1",
             "p5"
           ]

    assert titles.("filter: {title: {like: \"%4\"}}") == ["p4"]
    assert titles.("sort: [{views: ASC}], limit: 2, offset: 2") == ["p3", "p4"]
    assert titles.("filter: {publishedOn: {isNull: false}}") == []
    assert length(titles.("filter: {publishedOn: {isNull: true}}")) == 5
    assert length(titles.("filter: {authorId: {eq: \"#{author.id}\"}}")) == 5
    assert length(titles.("filter: null, sort: null, limit: null, offset: null")) == 5
    assert titles.("limit: -1") == []

    assert length(
             data(Demo.Black, "{ listUsers(filter: {role: {eq: MEMBER}}) { id } }")["listUsers"]
           ) == 1

    assert data(Demo.Black, "{ listUsers(filter: {role: {in: [ADMIN]}}) { id } }")["listUsers"] ==
             []
  end

  test "a composite key takes one argument per field" do
    assert %{"getPostTag" => nil} =
             data(
               Demo.Black,
               "{ getPostTag(postId: \"#{Ecto.UUID.generate()}\", tagName: \"x\") { tagName } }"
             )
  end

  test "bad values are errors, not crashes" do
    assert [_] = messages(Demo.Black.run("{ listPosts(filter: {title: {eq: null}}) { id } }"))
    assert [_] = messages(Demo.Black.run("{ listPosts(filter: {title: {isNull: null}}) { id } }"))

    assert data(Demo.Black, "{ getPost(id: \"#{Ecto.UUID.generate()}\") { id } }") == %{
             "getPost" => nil
           }

    assert %{errors: [%{extensions: %{code: "BAD_REQUEST"}}]} = Demo.Black.run(%{})
    assert %{errors: _} = Demo.Black.run(%{"query" => "{", "variables" => nil})
    assert %{errors: _} = Demo.Black.run(%{"query" => "{ x }", "variables" => "x"})
  end

  # SQLite keeps ids as text, so there any text is an id that isn't found
  test "an id of the wrong shape" do
    queries = [
      "{ getPost(id: \"nope\") { id } }",
      "{ listPosts(filter: {authorId: {eq: \"nope\"}}) { id } }",
      "{ listPosts(filter: {authorId: {in: [\"nope\"]}}) { id } }"
    ]

    for query <- queries do
      result = Demo.Black.run(query)
      if Demo.postgres(), do: assert([_] = messages(result)), else: refute(result[:errors])
    end
  end

  test "lists are capped" do
    author = user()
    rows = for _ <- 1..510, do: %{id: Ecto.UUID.generate(), title: "x", author_id: author.id}
    for chunk <- Enum.chunk_every(rows, 100), do: Repo.insert_all(Post, chunk)
    assert length(data(Demo.Black, "{ listPosts { id } }")["listPosts"]) == 50
    assert length(data(Demo.Black, "{ listPosts(limit: 9999) { id } }")["listPosts"]) == 500
  end

  test "associations load in one query per level" do
    for n <- 1..10 do
      author = user(email: "u#{n}")

      for m <- 1..3,
          do: Repo.insert!(%Comment{body: "c", post_id: post(author, title: "#{m}").id})
    end

    {data, queries} =
      count_queries(fn ->
        data(
          Demo.Black,
          "{ listUsers { email posts { title author { email } comments { body } } } }"
        )
      end)

    assert queries == 4
    assert length(data["listUsers"]) == 10

    for user <- data["listUsers"] do
      assert length(user["posts"]) == 3
      for post <- user["posts"], do: assert(post["author"]["email"] == user["email"])
    end
  end

  test "many_to_many" do
    post = post(nil)
    Repo.insert!(%Tag{name: "elixir"})

    id = if Demo.postgres(), do: Ecto.UUID.dump!(post.id), else: post.id
    Repo.insert_all("posts_tags", [%{post_id: id, tag_name: "elixir"}])

    query = "{ listPosts { author { email } tags { name } } }"

    assert data(Demo.Writes, query) ==
             %{"listPosts" => [%{"author" => nil, "tags" => [%{"name" => "elixir"}]}]}
  end

  test "a table in another repo, with a type only its own app knows" do
    DocsRepo.insert!(%Note{contents: "plain text"})

    assert data(Demo.Black, "{ listNotes { contents } }") == %{
             "listNotes" => [%{"contents" => "plain text"}]
           }
  end

  test "a query over max_complexity is refused" do
    assert data(Demo.Strict, "{ listUsers { id email } }")

    assert [_ | _] =
             messages(Demo.Strict.run("{ listUsers { id email role accountId address1 } }"))
  end

  test "names follow the adapter" do
    user(address_1: "Main 1")

    assert data(Demo.Snake, "{ list_users(filter: {account_id: {eq: 1}}) { address_1 } }") ==
             %{"list_users" => [%{"address_1" => "Main 1"}]}
  end

  test "reads what an open transaction wrote" do
    Repo.transaction(fn ->
      author = user(email: "in transaction")
      post(author)
      query = "{ listPosts { author { email } } }"

      assert %{"listPosts" => [%{"author" => %{"email" => "in transaction"}}]} =
               data(Demo.Black, query)

      Repo.rollback(:done)
    end)
  end
end
