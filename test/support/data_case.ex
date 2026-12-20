defmodule Demo.DataCase do
  use ExUnit.CaseTemplate

  alias Demo.{Accounts.User, Blog, Docs.Note, Repo}

  using do
    quote do
      import Demo.DataCase
      alias Demo.{Accounts.User, Blog.Comment, Blog.Post, Blog.Tag, Docs.Note, DocsRepo, Repo}
    end
  end

  setup do
    for table <- ~w(posts_tags comments posts users tags), do: Repo.query!("DELETE FROM #{table}")
    Demo.DocsRepo.delete_all(Note)
    :ok
  end

  def user(fields \\ []) do
    Repo.insert!(struct(%User{email: "a@b.c", hashed_password: "HASH", account_id: 1}, fields))
  end

  def post(author, fields \\ []) do
    defaults = %Blog.Post{title: "Hello", internal_notes: "NOTE", account_id: 1}
    Repo.insert!(struct(%{defaults | author_id: author && author.id}, fields))
  end

  # Runs a query that has to succeed, and returns its data
  def data(module, query, variables \\ %{}, request \\ nil) do
    result = module.run(%{"query" => query, "variables" => variables}, request)
    refute result[:errors], inspect(result)
    result.data
  end

  def messages(result), do: Enum.map(result.errors, & &1.message)

  # Counts the SQL queries of a function
  def count_queries(fun) do
    test = self()
    ref = make_ref()

    :telemetry.attach(ref, [:demo, :repo, :query], &__MODULE__.forward/4, {test, ref})
    result = fun.()
    :telemetry.detach(ref)
    {result, count(ref, 0)}
  end

  def forward(_event, _measurements, _metadata, {test, ref}), do: send(test, ref)

  defp count(ref, total) do
    receive do
      ^ref -> count(ref, total + 1)
    after
      0 -> total
    end
  end
end
