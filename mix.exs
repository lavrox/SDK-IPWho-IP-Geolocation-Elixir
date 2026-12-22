defmodule IPWho.MixProject do
  use Mix.Project

  @version "1.0.0"
  @source_url "https://github.com/lavrox/SDK-IPWho-IP-Geolocation-Elixir"

  def project do
    [
      app: :ipwho,
      version: @version,
      elixir: "~> 1.15",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      name: "IPWho",
      description:
        "Elixir client for the IPWho.org IP geolocation API: country, city, " <>
          "coordinates, time zone, currency and ASN/ISP for IPv4 and IPv6.",
      source_url: @source_url,
      homepage_url: "https://www.ipwho.org",
      package: package(),
      docs: docs()
    ]
  end

  def application do
    [extra_applications: [:logger]]
  end

  defp deps do
    [
      {:req, "~> 0.6.1 or ~> 0.7.0"},
      {:jason, "~> 1.4"},
      {:plug, "~> 1.16", only: :test},
      {:ex_doc, "~> 0.34", only: :dev, runtime: false}
    ]
  end

  defp package do
    [
      licenses: ["MIT"],
      links: %{
        "IPWho.org" => "https://www.ipwho.org",
        "API docs" => "https://www.ipwho.org/docs",
        "GitHub" => @source_url
      },
      files: ~w(lib mix.exs README.md CHANGELOG.md LICENSE)
    ]
  end

  defp docs do
    [
      main: "readme",
      extras: ["README.md", "CHANGELOG.md"],
      source_ref: "v#{@version}",
      groups_for_modules: [
        Client: [IPWho, IPWho.Client],
        "Response data": [
          IPWho.Result,
          IPWho.GeoLocation,
          IPWho.Timezone,
          IPWho.Flag,
          IPWho.Currency,
          IPWho.Connection
        ],
        Errors: [IPWho.Error]
      ]
    ]
  end
end
