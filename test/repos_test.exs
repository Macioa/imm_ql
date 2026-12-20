defmodule ImmQL.ReposTest do
  use Demo.DataCase

  defp repos(module), do: Map.new(ImmQL.built(module).tables, &{&1.name, &1.repo})

  test "a table's own repo goes before its app's, and that before :repo" do
    repos = repos(Demo.AppRepos)

    assert repos.labels == Demo.DocsRepo
    assert repos.secrets == Demo.Repo
    assert repos(Demo.Neither).labels == Demo.Repo
  end

  test "an association between two repos isn't offered" do
    refute :secrets in Demo.AppRepos.list()[:labels]
    assert :secrets in Demo.Neither.list()[:labels]
  end

  test "a name that is neither a table nor one of the apps raises" do
    defmodule Unknown do
      use ImmQL, otp_app: :neither, repo: Demo.Repo, repos: [imm_ql: Demo.DocsRepo], auth: false
    end

    assert_raise ArgumentError, ~r/no Ecto schema for :imm_ql/, fn -> Unknown.list() end
  end
end
