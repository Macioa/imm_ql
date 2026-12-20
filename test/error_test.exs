defmodule ImmQL.ErrorTest do
  use Demo.DataCase

  import ExUnit.CaptureLog

  defp run(query), do: with_log(fn -> Demo.Raising.run(query, :actor) end)

  test "an exception only fails its own field" do
    post(nil)
    {result, log} = run("{ listPosts { title } listUsers { email } listTags { name } }")

    assert result.data == %{
             "listPosts" => [%{"title" => "Hello"}],
             "listUsers" => nil,
             "listTags" => nil
           }

    assert Map.new(result.errors, &{&1.path, &1.message}) == %{
             ["listUsers"] => "something went wrong",
             ["listTags"] => "pick an account first"
           }

    # the client isn't told what the log is
    refute inspect(result) =~ "no_such_column"
    assert log =~ "no_such_column"
    refute log =~ "pick an account first"
  end

  test "an association too" do
    post(user())
    {result, _log} = run("{ listPosts { title comments { body } author { email } } }")

    assert result.data["listPosts"] == [
             %{"title" => "Hello", "comments" => nil, "author" => nil}
           ]

    assert Map.new(result.errors, &{List.last(&1.path), &1.message}) == %{
             "comments" => "pick an account first",
             "author" => "something went wrong"
           }
  end

  test "and a write, which saves nothing" do
    {result, _log} =
      run(~s|mutation { createUser(input: {email: "a@b.c"}) { id } }|)

    assert %{data: %{"createUser" => nil}, errors: [%{message: "something went wrong"}]} = result
    assert Repo.aggregate(User, :count) == 0
  end
end
