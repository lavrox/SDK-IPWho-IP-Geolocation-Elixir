# Run with:  IPWHO_API_KEY=your-key mix run examples/lookup.exs [ip ...]
#
# Prints where each address is and which network it is on.

client = IPWho.new(System.fetch_env!("IPWHO_API_KEY"))

ips =
  case System.argv() do
    [] -> ["76.102.11.203"]
    given -> given
  end

{:ok, rows} = IPWho.bulk(client, ips)

for row <- rows do
  case row do
    {:ok, result} ->
      geo = result.geo_location
      net = result.connection

      place =
        [geo.city, geo.region, geo.country]
        |> Enum.reject(&is_nil/1)
        |> Enum.join(", ")

      IO.puts("""
      #{result.ip}
        place:   #{if place == "", do: "unknown", else: place}
        zone:    #{result.timezone.time_zone || "unknown"}
        network: AS#{net.asn_number} #{net.asn_org}
      """)

    {:error, error} ->
      IO.puts("#{error.ip}: #{error.message}")
  end
end
