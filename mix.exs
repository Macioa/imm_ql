defmodule ImmQL.MixProject do
  use Mix.Project

  def project do
    [
      app: :imm_ql,
      version: "1.0.1",
      elixir: "~> 1.18",
      elixirc_paths: elixirc_paths(Mix.env()),
      description:
        "An unopinionated Auto-GraphQL lib for Ecto with whitelist/blacklist control. " <>
          "Works with any elixir server.",
      package: package(),
      docs: docs(),
      deps: deps()
    ]
  end

  def application, do: [extra_applications: applications(Mix.env())]

  defp applications(:test), do: [:logger, :inets]
  defp applications(_), do: [:logger]

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    [
      {:ecto, "~> 3.12"},
      {:absinthe, "~> 1.7"},
      {:dataloader, "~> 2.0"},
      {:plug, "~> 1.16"},
      {:ecto_sqlite3, "~> 0.17", only: :test},
      {:postgrex, "~> 0.19", only: :test},
      {:jason, "~> 1.4", only: :test},
      {:bandit, "~> 1.5", only: :test},
      {:ex_doc, "~> 0.34", only: :dev, runtime: false}
    ]
  end

  defp package do
    [
      licenses: ["Apache-2.0"],
      links: %{"GitHub" => "https://github.com/Macioa/imm_ql"},
      files: ~w(lib docs .formatter.exs mix.exs README.md LICENSE)
    ]
  end

  defp docs, do: [main: "readme", extras: ["README.md", "docs/GETTING_STARTED.md" | pages()]]
  defp pages, do: Path.wildcard("docs/*.md") -- ["docs/GETTING_STARTED.md"]
end
