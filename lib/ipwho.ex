defmodule IPWho do
  @moduledoc """
  Elixir client for the [IPWho.org](https://www.ipwho.org) IP geolocation API.

  Look up where an IPv4 or IPv6 address is: country, region, city, coordinates,
  time zone, currency, flag and the network (ASN and ISP) it belongs to.

      client = IPWho.new(System.fetch_env!("IPWHO_API_KEY"))

      {:ok, result} = IPWho.lookup(client, "76.102.11.203")
      result.geo_location.country  #=> "United States"
      result.timezone.time_zone    #=> "America/Los_Angeles"
      result.connection.asn_number #=> 7922

  Get a free API key at [ipwho.org/free-plan](https://www.ipwho.org/free-plan).

  ## Functions

    * `lookup/2` - one address (`GET /ip/{ip}`)
    * `me/1` - the address the request comes from (`GET /me`)
    * `bulk/2` - several addresses in one request (`GET /bulk/{ips}`)

  Each has a `!` version that returns the result directly and raises
  `IPWho.Error` on failure.

  ## Results and errors

  Success is `{:ok, %IPWho.Result{}}`; failure is `{:error, %IPWho.Error{}}`.
  Match on the error's `:reason`:

      case IPWho.lookup(client, ip) do
        {:ok, result} -> result.geo_location.country
        {:error, %IPWho.Error{reason: :invalid_ip}} -> "not a public IP address"
        {:error, %IPWho.Error{reason: :rate_limited}} -> "daily quota used up"
        {:error, %IPWho.Error{} = error} -> Exception.message(error)
      end

  ## Fields that can be missing

  The API returns `null` where it has no answer, and this client keeps that as
  `nil`. `region` and `city` can be `nil`, and `currency` is `nil` for some
  addresses. Always handle `nil` before using a value:

      city = result.geo_location.city || "unknown city"

  ## Requests

  The API key goes in the `X-API-Key` header, not in the URL, and `inspect/1`
  on a client hides it. Requests use [Req](https://hex.pm/packages/req) with
  retries switched off, so a rate-limit answer comes back at once instead of
  being retried. Pass `:req_options` to `new/2` to change that or to add Req
  settings such as a proxy.

  The key is a request header, so anything that records whole requests (HTTP
  debug logging, Finch or Req telemetry handlers) can see it. Keep such logging
  off in production, or filter the `x-api-key` header.
  """

  alias IPWho.{Client, Error, Result}

  @version Mix.Project.config()[:version]
  @default_base_url "https://api.ipwho.org"

  @typedoc "An IP address as text (`\"76.102.11.203\"`) or as an `:inet` tuple (`{76, 102, 11, 203}`)."
  @type ip :: String.t() | :inet.ip_address()

  @typedoc "One row of a `bulk/2` answer: the result for that address, or why it failed."
  @type bulk_row :: {:ok, Result.t()} | {:error, Error.t()}

  @doc """
  Builds a client.

  ## Options

    * `:base_url` - defaults to `"#{@default_base_url}"`
    * `:receive_timeout` - milliseconds to wait for an answer, default `30_000`
    * `:user_agent` - sent as the `User-Agent` header; defaults to `"ipwho-elixir/#{@version}"`
    * `:req_options` - extra options for `Req.request/1`, such as `:connect_options`,
      `:retry` or `:headers`. Extra `:headers` are added to the request; the
      `x-api-key` header and `redirect: false` (so the key is never sent to
      another host) cannot be overridden

  Raises `ArgumentError` when the API key is empty or contains characters that
  cannot be sent in a header (anything but printable ASCII, no spaces), and for
  unknown options.

  ## Examples

      client = IPWho.new(System.fetch_env!("IPWHO_API_KEY"))
      client = IPWho.new(key, receive_timeout: 5_000)
  """
  @spec new(String.t(), keyword()) :: Client.t()
  def new(api_key, opts \\ []) when is_binary(api_key) and is_list(opts) do
    api_key = String.trim(api_key)

    if api_key == "" do
      raise ArgumentError, "IPWho: the API key is empty"
    end

    unless Regex.match?(~r/\A[\x21-\x7E]+\z/, api_key) do
      raise ArgumentError,
            "IPWho: the API key contains characters that cannot be sent in a header " <>
              "(only printable ASCII without spaces is allowed). Check it for line breaks " <>
              "or hidden characters from copy and paste."
    end

    opts =
      Keyword.validate!(opts,
        base_url: @default_base_url,
        receive_timeout: 30_000,
        user_agent: "ipwho-elixir/#{@version}",
        req_options: []
      )

    %Client{
      api_key: api_key,
      base_url: opts |> Keyword.fetch!(:base_url) |> String.trim_trailing("/"),
      receive_timeout: Keyword.fetch!(opts, :receive_timeout),
      user_agent: Keyword.fetch!(opts, :user_agent),
      req_options: Keyword.fetch!(opts, :req_options)
    }
  end

  @doc """
  Looks up one IPv4 or IPv6 address (`GET /ip/{ip}`).

  Returns `{:error, %IPWho.Error{reason: :invalid_ip}}` for text that is not an
  address and for private or reserved ranges such as `192.168.0.1`.

  ## Examples

      {:ok, result} = IPWho.lookup(client, "76.102.11.203")
      {:ok, result} = IPWho.lookup(client, {76, 102, 11, 203})
      {:ok, result} = IPWho.lookup(client, "2606:4700:4700::1111")
  """
  @spec lookup(Client.t(), ip()) :: {:ok, Result.t()} | {:error, Error.t()}
  def lookup(%Client{} = client, ip) do
    address = normalize_ip(ip)

    case local_error(address) do
      nil -> client |> request("/ip/" <> encode_segment(address)) |> single()
      error -> {:error, error}
    end
  end

  @doc "Like `lookup/2`, but returns the `IPWho.Result` or raises `IPWho.Error`."
  @spec lookup!(Client.t(), ip()) :: Result.t()
  def lookup!(%Client{} = client, ip), do: client |> lookup(ip) |> unwrap!()

  @doc """
  Looks up the address the request is made from (`GET /me`).

  From a server this is the server's own address, so it says nothing about your
  visitors. To locate a visitor, pass their address to `lookup/2`.
  """
  @spec me(Client.t()) :: {:ok, Result.t()} | {:error, Error.t()}
  def me(%Client{} = client), do: client |> request("/me") |> single()

  @doc "Like `me/1`, but returns the `IPWho.Result` or raises `IPWho.Error`."
  @spec me!(Client.t()) :: Result.t()
  def me!(%Client{} = client), do: client |> me() |> unwrap!()

  @doc """
  Looks up several addresses in one request (`GET /bulk/{ips}`).

  Returns `{:ok, rows}` with one row per address, in the order you gave them.
  Each row is `{:ok, %IPWho.Result{}}` or `{:error, %IPWho.Error{}}`, so one bad
  address does not fail the others. When the daily quota runs out partway
  through, the remaining rows are `{:error, %IPWho.Error{reason: :rate_limited}}`.
  Entries that are blank, hold a comma, or are `"."` or `".."` are not sent: they
  come back in their place as `{:error, %IPWho.Error{reason: :invalid_ip}}`.

  The whole call returns `{:error, error}` only when the request itself fails
  (for example with a rejected API key) or the reply is not the documented shape,
  including a row count that differs from the number of addresses sent.

  An empty list returns `{:ok, []}` without sending a request.

  ## Examples

      {:ok, rows} = IPWho.bulk(client, ["76.102.11.203", "1.1.1.1", "192.168.0.1"])

      for row <- rows do
        case row do
          {:ok, result} -> {result.ip, result.geo_location.country}
          {:error, error} -> {error.ip, error.message}
        end
      end
  """
  @spec bulk(Client.t(), [ip()]) :: {:ok, [bulk_row()]} | {:error, Error.t()}
  def bulk(%Client{}, []), do: {:ok, []}

  def bulk(%Client{} = client, ips) when is_list(ips) do
    # Blank entries, entries holding a comma and "." / ".." cannot be sent as one address,
    # so they get an :invalid_ip row in their place and the rest is sent.
    checked =
      Enum.map(ips, fn ip ->
        address = normalize_ip(ip)
        {address, local_error(address)}
      end)

    to_send = for {address, nil} <- checked, do: address

    with {:ok, rows} <- bulk_request(client, to_send) do
      {:ok, merge_rows(checked, rows)}
    end
  end

  defp bulk_request(_client, []), do: {:ok, []}

  defp bulk_request(client, addresses) do
    path = "/bulk/" <> Enum.map_join(addresses, ",", &encode_segment/1)

    with {:ok, body} <- request(client, path) do
      case body do
        %{"success" => true, "data" => %{"responseArray" => rows}}
        when is_list(rows) and length(rows) == length(addresses) ->
          {:ok, Enum.map(rows, &bulk_row/1)}

        %{"success" => true, "data" => %{"responseArray" => rows}} when is_list(rows) ->
          {:error,
           Error.invalid_response(
             "Bulk reply has #{length(rows)} rows for #{length(addresses)} addresses"
           )}

        _ ->
          {:error, api_failure(body, "Unexpected bulk response")}
      end
    end
  end

  # Puts the rows the API returned back in the caller's order around the local errors.
  defp merge_rows(checked, rows) do
    {merged, []} =
      Enum.map_reduce(checked, rows, fn
        {_address, nil}, [row | rest] ->
          {row, rest}

        {address, %Error{} = error}, rest ->
          {{:error, %{error | ip: if(address == "", do: nil, else: address)}}, rest}
      end)

    merged
  end

  @doc "Like `bulk/2`, but returns the rows or raises `IPWho.Error`. Rows can still be `{:error, _}`."
  @spec bulk!(Client.t(), [ip()]) :: [bulk_row()]
  def bulk!(%Client{} = client, ips), do: client |> bulk(ips) |> unwrap!()

  # -- requests ---------------------------------------------------------------

  defp request(%Client{} = client, path) do
    {extra_headers, req_options} = Keyword.pop(client.req_options, :headers, [])

    # Names are normalised the way Req does it (atoms: "_" becomes "-"), then compared
    # without case, so a user's header can never duplicate or replace ours.
    extra_headers = Enum.map(extra_headers, fn {name, value} -> {header_name(name), value} end)
    has_user_agent? = Enum.any?(extra_headers, fn {name, _} -> name == "user-agent" end)

    headers =
      Enum.reject(extra_headers, fn {name, _} -> name == "x-api-key" end) ++
        if(has_user_agent?, do: [], else: [{"user-agent", client.user_agent}]) ++
        [{"x-api-key", client.api_key}]

    options =
      [
        base_url: client.base_url,
        method: :get,
        receive_timeout: client.receive_timeout,
        retry: false,
        decode_body: false
      ]
      |> Keyword.merge(req_options)
      |> Keyword.merge(url: path, headers: headers, redirect: false)

    case Req.request(options) do
      {:ok, %Req.Response{status: status, body: body}} when status in 200..299 ->
        {:ok, decode(body)}

      {:ok, %Req.Response{status: status, body: body}} ->
        {:error, Error.from_http(status, decode(body))}

      {:error, exception} ->
        {:error, client.api_key |> Error.transport(exception)}
    end
  end

  defp header_name(name) when is_atom(name) do
    name |> Atom.to_string() |> String.replace("_", "-") |> String.downcase()
  end

  defp header_name(name), do: name |> to_string() |> String.downcase()

  # Decoding is done here (Req's own is off) so a body that is not valid JSON, whatever its
  # content type says, becomes an IPWho.Error instead of an exception inside Req.
  defp decode(body) when is_binary(body) do
    case Jason.decode(body) do
      {:ok, decoded} -> decoded
      {:error, _} -> body
    end
  end

  defp decode(body), do: body

  defp single({:error, _} = error), do: error

  defp single({:ok, %{"success" => true, "data" => %{} = data}}), do: {:ok, Result.from_map(data)}

  defp single({:ok, body}), do: {:error, api_failure(body, "Unexpected response")}

  defp bulk_row(%{"success" => true, "data" => %{} = data}), do: {:ok, Result.from_map(data)}
  defp bulk_row(%{"success" => true} = row), do: {:ok, Result.from_map(row)}
  defp bulk_row(%{} = row), do: {:error, Error.from_row(row)}
  defp bulk_row(_), do: {:error, %{Error.invalid_response("Unexpected bulk row") | status: nil}}

  defp api_failure(%{} = body, message), do: Error.from_body(200, body, message)
  defp api_failure(_, message), do: Error.invalid_response(message)

  defp unwrap!({:ok, value}), do: value
  defp unwrap!({:error, %Error{} = error}), do: raise(error)

  # -- input handling ---------------------------------------------------------

  defp normalize_ip(ip) when is_binary(ip), do: String.trim(ip)

  defp normalize_ip(ip) when is_tuple(ip) do
    case :inet.ntoa(ip) do
      {:error, _} -> raise ArgumentError, "IPWho: #{inspect(ip)} is not an IP address tuple"
      charlist -> List.to_string(charlist)
    end
  end

  defp normalize_ip(other) do
    raise ArgumentError, "IPWho: expected an IP address string or tuple, got: #{inspect(other)}"
  end

  # One path segment: encodes ":" in IPv6 and anything unexpected.
  defp encode_segment(value), do: URI.encode(value, &URI.char_unreserved?/1)

  defp local_error(address) do
    cond do
      address == "" ->
        %Error{reason: :invalid_ip, message: "The IP address is empty", ip: nil}

      address in [".", ".."] or String.contains?(address, ",") ->
        %Error{
          reason: :invalid_ip,
          message: "Not an IP address: #{inspect(address)}",
          ip: address
        }

      true ->
        nil
    end
  end
end
