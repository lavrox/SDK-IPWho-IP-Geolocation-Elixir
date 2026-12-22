# IPWho ([IPWho.org](https://www.ipwho.org)) Elixir package

[![Hex.pm](https://img.shields.io/hexpm/v/ipwho?style=flat-square)](https://hex.pm/packages/ipwho) [![HexDocs](https://img.shields.io/badge/hexdocs-ipwho-purple?style=flat-square)](https://hexdocs.pm/ipwho) [![license](https://img.shields.io/badge/license-MIT-green.svg)](https://github.com/lavrox/SDK-IPWho-IP-Geolocation-Elixir/blob/main/LICENSE)

Elixir client for the [IPWho.org](https://www.ipwho.org) **IP geolocation API**: look up the country, region, city, coordinates, time zone, currency, flag and network (ASN and ISP) of any IPv4 or IPv6 address. It has three calls: `lookup` for one address, `me` for the address the request comes from, and `bulk` for several addresses at once.

- Product: [ipwho.org](https://www.ipwho.org)
- API docs: [ipwho.org/docs](https://www.ipwho.org/docs)
- Package docs: [hexdocs.pm/ipwho](https://hexdocs.pm/ipwho)
- Get an API key: [ipwho.org/free-plan](https://www.ipwho.org/free-plan) (free [Lavrox](https://lavrox.com) account)
- Live API host: `https://api.ipwho.org`

## Installation

Add `ipwho` to your dependencies in `mix.exs`:

```elixir
def deps do
  [
    {:ipwho, "~> 1.0"}
  ]
end
```

Needs Elixir 1.15 or later; built and tested on Elixir 1.18 (OTP 27). HTTP is done with [Req](https://hex.pm/packages/req) 0.6.1 or later (tested with 0.6.3 and 0.7.5).

## Quick start

```elixir
client = IPWho.new(System.fetch_env!("IPWHO_API_KEY"))

{:ok, result} = IPWho.lookup(client, "76.102.11.203")

result.ip                        #=> "76.102.11.203"
result.geo_location.country      #=> "United States"
result.geo_location.region       #=> "California"
result.geo_location.city         #=> "Los Altos"
result.timezone.time_zone        #=> "America/Los_Angeles"
result.connection.asn_number     #=> 7922
result.connection.asn_org        #=> "Comcast Cable Communications, LLC"
```

The API key is sent in the `X-API-Key` header, so it is never part of a URL, and `inspect(client)` hides it. Keep the key in an environment variable or your secrets store, not in source code.

## Looking up addresses

```elixir
# One address, as text, an :inet tuple, IPv4 or IPv6
{:ok, result} = IPWho.lookup(client, "76.102.11.203")
{:ok, result} = IPWho.lookup(client, {76, 102, 11, 203})
{:ok, result} = IPWho.lookup(client, "2606:4700:4700::1111")

# The address the request comes from (from a server, that is the server's own)
{:ok, result} = IPWho.me(client)

# Several at once: one row per address, in the order you gave them
{:ok, rows} = IPWho.bulk(client, ["76.102.11.203", "1.1.1.1", "192.168.0.1"])

for row <- rows do
  case row do
    {:ok, result} -> IO.puts("#{result.ip}: #{result.geo_location.country || "unknown"}")
    {:error, error} -> IO.puts("#{error.ip}: #{error.message}")
  end
end
```

Each call also has a `!` version (`lookup!/2`, `me!/1`, `bulk!/2`) that returns the value directly and raises `IPWho.Error` when the call fails.

A bulk call returns `{:ok, rows}` even when some addresses fail, so one private or reserved address does not spoil the rest. Blank entries, entries holding a comma, and `.` or `..` are not sent; they come back as `:invalid_ip` rows in their place. Only a failure of the whole request, such as a rejected API key, returns `{:error, error}`.

## What comes back

`IPWho.Result` has these fields (full list on [HexDocs](https://hexdocs.pm/ipwho)):

| Field | Struct | Examples |
|---|---|---|
| `geo_location` | `IPWho.GeoLocation` | `country`, `country_code`, `region`, `city`, `postal_code`, `latitude`, `longitude`, `accuracy_radius`, `is_in_eu`, `dial_code` |
| `timezone` | `IPWho.Timezone` | `time_zone`, `abbr`, `offset`, `is_dst`, `utc`, `current_time` |
| `flag` | `IPWho.Flag` | `flag_icon`, `flag_unicode` |
| `currency` | `IPWho.Currency` | `code`, `symbol`, `name`, `name_plural` |
| `connection` | `IPWho.Connection` | `asn_number`, `asn_org`, `isp`, `org`, `domain`, `connection_type` |
| `raw` | map | the decoded JSON for the address, exactly as the API sent it |

### Missing values are `nil`

The API sends `null` where it has no answer, and the package keeps that as `nil`. `region` and `city` can be `nil`, and `currency` is `nil` for some addresses such as `1.1.1.1`. Handle `nil` before you use a value:

```elixir
city = result.geo_location.city || "unknown city"
currency = result.currency && result.currency.code
```

`connection_type` is `"Cable/DSL"`, `"Cellular"`, `"Corporate"`, `"Satellite"` or `nil`. It describes the network. Cloud and hosting networks show as `"Corporate"`, which also covers offices and VPNs.

## Errors

A failed call returns `{:error, %IPWho.Error{}}`. Match on `reason`:

```elixir
case IPWho.lookup(client, ip) do
  {:ok, result} ->
    result.geo_location.country

  {:error, %IPWho.Error{reason: :invalid_ip}} ->
    "not a public IP address"

  {:error, %IPWho.Error{reason: :unauthorized}} ->
    "check the API key"

  {:error, %IPWho.Error{reason: :rate_limited}} ->
    "daily quota used up"

  {:error, %IPWho.Error{} = error} ->
    Exception.message(error)
end
```

| `reason` | Meaning |
|---|---|
| `:invalid_ip` | HTTP 404 (not an IP address, or a private or reserved range such as `192.168.0.1`), or an entry rejected before sending (blank, or holding a comma) |
| `:unauthorized` | HTTP 401 or 403: the API key is missing or rejected |
| `:rate_limited` | HTTP 429: the daily request quota is used up |
| `:http_error` | any other non-2xx status |
| `:invalid_response` | the reply was not the JSON the API documents |
| `:transport` | no answer: timeout, DNS or TLS failure |

The error also carries `status`, `code` (the API's own code, such as `"invalid_api_key"`) and, for failed rows of a bulk call, `ip`.

## Options

```elixir
client =
  IPWho.new(key,
    receive_timeout: 5_000,                 # milliseconds, default 30_000
    base_url: "https://api.ipwho.org",      # default
    user_agent: "my-app/1.0",               # default "ipwho-elixir/<version>"
    req_options: [connect_options: [timeout: 2_000]]  # extra Req options
  )
```

Retries are off by default, so a rate-limit answer returns at once. To retry network failures (but never a used-up quota), pass a retry function:

```elixir
IPWho.new(key,
  req_options: [
    retry: fn _request, response_or_error -> match?(%Req.TransportError{}, response_or_error) end,
    max_retries: 2
  ]
)
```

Extra `headers` in `req_options` are added to the request. The `x-api-key` header and `redirect: false` can't be overridden, so the key is never sent to another host. The key is a request header, so anything that records whole requests (HTTP debug logging, Finch or Req telemetry handlers) can see it: keep that logging off in production or filter the header.

## Development

```bash
mix deps.get
mix test      # tests use Req.Test, no network and no API key
mix docs      # builds the HexDocs pages into doc/
```

See [`examples/lookup.exs`](https://github.com/lavrox/SDK-IPWho-IP-Geolocation-Elixir/blob/main/examples/lookup.exs) for a runnable script:

```bash
IPWHO_API_KEY=your-key mix run examples/lookup.exs 76.102.11.203
```

## License

MIT. See [LICENSE](https://github.com/lavrox/SDK-IPWho-IP-Geolocation-Elixir/blob/main/LICENSE).
