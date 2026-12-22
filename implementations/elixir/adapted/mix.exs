defmodule Hegel.Adapted.MixProject do
  use Mix.Project

  def project do
    engine = Path.wildcard("../lib/**/*.ex") -- ["../lib/hegel/generators.ex"]

    [
      app: :hegel,
      version: "0.1.0",
      elixir: "~> 1.18",
      elixirc_paths: ["lib" | Enum.map(engine, &Path.expand/1)],
      deps: []
    ]
  end
end
