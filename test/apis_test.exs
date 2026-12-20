defmodule ImmQL.ApisTest do
  # Compiles GraphQL modules inside an umbrella written to a temporary folder
  use ExUnit.Case

  @core %{
    "neither/lib/label.ex" => "defmodule Neither.Label do\nschema \"labels\" do\nend\nend",
    "neither/lib/secret.ex" => "defmodule Neither.Secret do\nschema \"secrets\" do\nend\nend",
    "neither/lib/labels.ex" => """
    defmodule Neither.Labels do
      alias Neither.Label
      def all, do: Neither.Repo.all(Label)
    end
    """,
    "web/lib/web/controllers/label_controller.ex" => """
    defmodule Web.LabelController do
      use Web, :controller
      alias Neither.Labels
      plug Auth.Plugs.Check
      def index(conn, _), do: json(conn, Labels.all())
    end
    """,
    "web/lib/web/telemetry.ex" => "defmodule Web.Telemetry do\nalias Neither.Secret\nend",
    "auth/lib/plugs.ex" => "defmodule Auth.Plugs.Check do\nalias Neither.Secret\nend",
    "partner/lib/partner/secret_controller.ex" => """
    defmodule Partner.SecretController do
      alias Neither, as: Core
      def index(_, _), do: Core.Secret
    end
    """,
    "empty/lib/empty.ex" => "defmodule Empty do\nend"
  }

  setup do
    root = Path.join(System.tmp_dir!(), "imm_ql_apis_#{System.unique_integer([:positive])}")
    write(root, @core)
    File.mkdir_p!(Path.join(root, "graphql"))
    on_exit(fn -> File.rm_rf!(root) end)
    {:ok, root: root}
  end

  defp write(root, files) do
    for {path, content} <- files do
      File.mkdir_p!(Path.dirname(Path.join(root, path)))
      File.write!(Path.join(root, path), content)
    end
  end

  defp compile(root, apis, lists \\ "", name \\ nil) do
    name = name || "Demo.Apis#{System.unique_integer([:positive])}"
    opts = "otp_app: :neither, repo: Demo.Repo, auth: false, apis: #{inspect(apis)}"

    in_app(root, fn ->
      [{module, _} | _] =
        Code.compile_string("defmodule #{name} do\nuse ImmQL, #{opts}\n#{lists}\nend")

      module
    end)
  end

  defp in_app(root, fun), do: File.cd!(Path.join(root, "graphql"), fun)
  defp tables(module), do: Keyword.keys(module.list())

  defp in_component_release(fun) do
    System.put_env("IMM_RELEASE_SHAKE", "true")
    fun.()
  after
    System.delete_env("IMM_RELEASE_SHAKE")
  end

  describe "lists over the detected schemas" do
    test "neither: all detected schemas, through contexts, and nothing else", %{root: root} do
      assert root |> compile([:web]) |> tables() == [:labels]
      assert root |> compile([:partner]) |> tables() == [:secrets]
      assert root |> compile([:web, :partner]) |> tables() == [:labels, :secrets]
      assert root |> compile(:web) |> tables() == [:labels]
    end

    test "blank lists are the same as neither", %{root: root} do
      blank = "whitelist []\nblacklist []"
      assert root |> compile([:web, :partner], blank) |> tables() == [:labels, :secrets]
    end

    test "only a whitelist: the others are blacklisted", %{root: root} do
      module = compile(root, [:web, :partner], "whitelist labels: [:id]\nblacklist []")
      assert module.list() == [labels: [:id]]
    end

    test "only a blacklist: the others are whitelisted", %{root: root} do
      module = compile(root, [:web, :partner], "whitelist []\nblacklist [:labels]")
      assert tables(module) == [:secrets]
    end

    test "both: a whitelist with exceptions", %{root: root} do
      lists = "whitelist [:labels, :secrets]\nblacklist secrets: [:hint], labels: [:secrets]"

      assert compile(root, [:web, :partner], lists).list() ==
               [labels: [:id, :name], secrets: [:id, :label_id, :label]]
    end

    test "secrets stay hidden until the whitelist names them", %{root: root} do
      refute :value in compile(root, [:partner]).list()[:secrets]
      assert compile(root, [:partner], "whitelist secrets: [:value]").list()[:secrets] == [:value]
    end

    test "an association to a schema no API uses doesn't show", %{root: root} do
      assert compile(root, [:web]).list() == [labels: [:id, :name]]
    end

    test "listing a schema no API uses raises", %{root: root} do
      module = compile(root, [:web], "blacklist [:secrets]")
      assert_raise ArgumentError, ~r/no Ecto schema for :secrets/, fn -> module.list() end
    end
  end

  test "an API without schemas starts, and says so when asked", %{root: root} do
    module = compile(root, [:empty], "whitelist []\nblacklist []")
    assert module.list() == []
    start_supervised!(module)
    assert %{errors: [%{message: message}]} = module.run("{ listLabels { id } }")
    assert message =~ "nothing to query yet"
  end

  test "a controller added later is noticed", %{root: root} do
    module = compile(root, [:web])
    refute in_app(root, &module.__mix_recompile__?/0)

    write(root, %{"web/lib/web/new_controller.ex" => "defmodule Web.New do\nNeither.Secret\nend"})
    assert in_app(root, &module.__mix_recompile__?/0)
    assert root |> compile([:web]) |> tables() == [:labels, :secrets]
  end

  describe "a release without the source of the APIs" do
    test "compiles from the saved schemas", %{root: root} do
      compile(root, [:web], "", "Demo.ApisSaved")
      compile(root, [:partner], "", "Demo.ApisSaved2")
      File.rm_rf!(Path.join(root, "web"))

      Code.put_compiler_option(:ignore_module_conflict, true)
      module = compile(root, [:web], "", "Demo.ApisSaved")
      assert tables(module) == [:labels]
      refute in_app(root, &module.__mix_recompile__?/0)
    after
      Code.put_compiler_option(:ignore_module_conflict, false)
    end

    test "isn't misled by the part of an API it holds", %{root: root} do
      compile(root, [:web], "", "Demo.ApisPart")
      File.rm_rf!(Path.join(root, "web/lib/web/controllers"))

      Code.put_compiler_option(:ignore_module_conflict, true)
      module = in_component_release(fn -> compile(root, [:web], "", "Demo.ApisPart") end)
      assert tables(module) == [:labels]
    after
      Code.put_compiler_option(:ignore_module_conflict, false)
    end

    test "raises when nothing was saved", %{root: root} do
      assert_raise ArgumentError, ~r/can't find the source of \[:nope\]/, fn ->
        compile(root, [:nope])
      end
    end
  end

  test "a detected schema that can't be loaded names the missing dependency", %{root: root} do
    write(root, %{
      "web/lib/web/own.ex" => "defmodule Web.Own do\nschema \"owns\" do\nend\nend",
      "web/lib/web/own_controller.ex" => "defmodule Web.OwnController do\nalias Web.Own\nend"
    })

    module = compile(root, [:web])
    assert_raise ArgumentError, ~r/Web.Own, which can't be loaded/, fn -> module.list() end
  end

  test "without :apis nothing is read or saved", %{root: root} do
    assert root |> compile([]) |> tables() == [:labels, :secrets]
    refute File.exists?(Path.join(root, "graphql/priv"))
  end
end
