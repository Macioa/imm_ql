:ok = :application.load({:application, :neither, [modules: [Neither.Label, Neither.Secret]]})

options = fn repo ->
  name = "imm_ql_test_" <> (repo |> inspect() |> String.downcase() |> String.replace(".", "_"))

  case Demo.postgres() do
    nil -> [database: Path.join(System.tmp_dir!(), name <> ".db")]
    url -> [url: url <> "/" <> name]
  end
end

for repo <- [Demo.Repo, Demo.DocsRepo] do
  options = [pool_size: if(Demo.postgres(), do: 2, else: 1), log: false] ++ options.(repo)
  config = Ecto.Repo.Supervisor.init_config(:runtime, repo, :imm_ql, options) |> elem(1)
  repo.__adapter__().storage_down(config)
  :ok = repo.__adapter__().storage_up(config)
  {:ok, _} = repo.start_link(options)
  Ecto.Migrator.up(repo, 1, Demo.Migration, log: false)

  ExUnit.after_suite(fn _ ->
    Supervisor.stop(repo)
    repo.__adapter__().storage_down(config)
  end)
end

ExUnit.start()
