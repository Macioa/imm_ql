defmodule ImmQL.MutationTest do
  use Demo.DataCase

  test "creates, updates and deletes through the changeset" do
    create =
      "mutation($input: PostInput!) { createPost(input: $input) { id title price meta labels } }"

    input = %{
      "title" => "New",
      "price" => "1.25",
      "labels" => ["x"],
      "meta" => %{"camelKey" => %{"snake_key" => [1, true, nil]}}
    }

    %{"createPost" => %{"id" => id} = created} = data(Demo.Writes, create, %{"input" => input})
    assert Map.take(created, ["title", "price", "labels", "meta"]) == input
    assert %{title: "New", views: 0} = Repo.get!(Post, id)

    update =
      "mutation($id: ID!) { updatePost(id: $id, input: {views: 7, title: null}) { views } }"

    result = Demo.Writes.run(%{"query" => update, "variables" => %{"id" => id}})
    assert [%{message: "title can't be blank", extensions: %{field: "title"}}] = strip(result)
    assert Repo.get!(Post, id).views == 0

    update = "mutation($id: ID!) { updatePost(id: $id, input: {views: 7}) { views title } }"

    assert data(Demo.Writes, update, %{"id" => id}) == %{
             "updatePost" => %{"views" => 7, "title" => "New"}
           }

    delete = "mutation($id: ID!) { deletePost(id: $id) { title } }"
    assert data(Demo.Writes, delete, %{"id" => id}) == %{"deletePost" => %{"title" => "New"}}

    assert messages(Demo.Writes.run(%{"query" => delete, "variables" => %{"id" => id}})) == [
             "not found"
           ]
  end

  defp strip(%{errors: errors}), do: Enum.map(errors, &Map.take(&1, [:message, :extensions]))

  test "Json literals, enums, embeds and binaries go in" do
    query = """
    mutation { createUser(input: {email: "new", role: ADMIN, address1: "M", signature: "/wA=",
      address: {city: "Oslo"}}) { id role address signature } }
    """

    assert %{
             "createUser" =>
               %{"id" => id, "role" => "ADMIN", "address" => %{"city" => "Oslo"}} = user
           } =
             data(Demo.Writes, query)

    assert user["signature"] == "/wA="
    assert %{role: :admin, address_1: "M", signature: <<255, 0>>} = Repo.get!(User, id)

    result = Demo.Writes.run("mutation { createUser(input: {email: \"n\", address: {}}) { id } }")

    assert Enum.sort(messages(result)) == [
             "address is invalid",
             "email should be at least 3 character(s)"
           ]
  end

  test "an error doesn't name a hidden field" do
    result = Demo.Strict.run("mutation { createUser(input: {email: \"x\"}) { id } }")
    assert messages(result) == ["a field that isn't exposed is invalid"]
  end

  test "operations not allowed, or impossible, don't exist" do
    user = user()
    assert %{errors: _} = Demo.Writes.run("mutation { deleteUser(id: \"#{user.id}\") { id } }")
    # comments and dates have no changeset
    assert %{errors: _} =
             Demo.Writes.run("mutation { createComment(input: {body: \"x\"}) { id } }")

    # users are whitelisted without their key
    assert %{errors: _} = Demo.White.run("{ getUser(id: \"#{user.id}\") { email } }")
  end

  test "a broken constraint is an error, not a crash" do
    author = user()
    post(author)
    query = "mutation { deleteUser(id: \"#{author.id}\") { id } }"
    assert messages(Demo.Strict.run(query)) == ["breaks a constraint of the database"]

    query =
      "mutation { createPost(input: {title: \"x\", authorId: \"#{Ecto.UUID.generate()}\"}) { id } }"

    assert messages(Demo.Writes.run(query)) == ["breaks a constraint of the database"]
  end

  test "a changeset of three arguments gets the actor" do
    create = "mutation { createTicket(input: {title: \"a\"}) { id title accountId } }"

    assert %{"createTicket" => %{"id" => id, "title" => "a", "accountId" => 7}} =
             data(Demo.Tickets, create, %{}, "account 7")

    update = "mutation { updateTicket(id: #{id}, input: {title: \"b\"}) { title accountId } }"

    assert data(Demo.Tickets, update, %{}, "account 7") ==
             %{"updateTicket" => %{"title" => "b", "accountId" => 7}}

    assert messages(Demo.Tickets.run(update, "account 8")) == ["not found"]

    blank = "mutation { createTicket(input: {title: \"\"}) { id } }"
    assert messages(Demo.Tickets.run(blank, "account 7")) == ["title can't be blank"]

    # a hidden token can't be written either
    token = "mutation { createTicket(input: {title: \"a\", token: \"x\"}) { id } }"
    assert %{errors: [_ | _]} = Demo.Tickets.run(token, "account 7")
  end

  test "without auth there is no actor to give, so no create or update" do
    for mutation <- ["createTicket(input: {token: \"x\"})", "updateTicket(id: 1, input: {})"] do
      assert ["Cannot query field" <> _ | _] =
               messages(Demo.TicketTokens.run("mutation { #{mutation} { id } }"))
    end
  end
end
