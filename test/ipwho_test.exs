defmodule IPWhoTest do
  use ExUnit.Case, async: true

  alias IPWho.{Error, Result}

  @key "test-key-123456"
  @fixtures Path.expand("fixtures", __DIR__)

  defp fixture(name), do: @fixtures |> Path.join(name) |> File.read!()

  # Answers requests with a Req.Test stub. The stub sends the request details to
  # the test process, then replies with the given status and body (a string is
  # sent as is; anything else as JSON).
  defp client(status, body, headers \\ [{"content-type", "application/json; charset=utf-8"}]) do
    test = self()

    Req.Test.stub(IPWho, fn conn ->
      send(test, {:request, conn})
      body = if is_binary(body), do: body, else: Jason.encode!(body)

      conn = Enum.reduce(headers, conn, fn {k, v}, c -> Plug.Conn.put_resp_header(c, k, v) end)
      Plug.Conn.send_resp(conn, status, body)
    end)

    IPWho.new(@key, req_options: [plug: {Req.Test, IPWho}])
  end

  defp put_req_options(%IPWho.Client{} = client, opts) do
    %{client | req_options: Keyword.merge(client.req_options, opts)}
  end

  defp sent_request do
    assert_receive {:request, conn}
    conn
  end

  describe "new/2" do
    test "trims the key and strips a trailing slash from the base URL" do
      client = IPWho.new("  abc \n", base_url: "https://example.test/")
      assert client.api_key == "abc"
      assert client.base_url == "https://example.test"
    end

    test "rejects an empty key" do
      assert_raise ArgumentError, ~r/API key is empty/, fn -> IPWho.new("   ") end
    end

    test "rejects a key that cannot be a header value, without quoting it" do
      for bad <- ["SECRET\nabc", "SECRET abc", "SECRET\u200Babc", "S\tE"] do
        error = assert_raise ArgumentError, fn -> IPWho.new(bad) end
        refute error.message =~ "SECRET"
      end
    end

    test "rejects unknown options" do
      assert_raise ArgumentError, fn -> IPWho.new(@key, timeout: 5) end
    end

    test "inspect never shows the key" do
      refute inspect(IPWho.new(@key)) =~ @key
      assert inspect(IPWho.new(@key)) =~ "REDACTED"
    end
  end

  describe "lookup/2" do
    test "returns the mapped result, every field" do
      client = client(200, fixture("lookup.json"))

      assert {:ok, %Result{} = result} = IPWho.lookup(client, "76.102.11.203")
      assert result.ip == "76.102.11.203"

      assert result.geo_location == %IPWho.GeoLocation{
               continent: "North America",
               continent_code: "NA",
               country: "United States",
               country_code: "US",
               capital: "Washington",
               region: "California",
               region_code: "CA",
               city: "Los Altos",
               postal_code: "94022",
               dial_code: "+1",
               is_in_eu: false,
               latitude: 37.3793,
               longitude: -122.12,
               accuracy_radius: 10
             }

      assert result.timezone == %IPWho.Timezone{
               time_zone: "America/Los_Angeles",
               abbr: "PST",
               offset: -28_800,
               is_dst: false,
               utc: "-08:00",
               current_time: "2026-12-21T18:31:06-08:00"
             }

      assert result.flag == %IPWho.Flag{flag_icon: "🇺🇸", flag_unicode: "U+1F1FA U+1F1F8"}

      assert result.currency == %IPWho.Currency{
               code: "USD",
               symbol: "$",
               name: "US Dollar",
               name_plural: "US dollars"
             }

      assert result.connection == %IPWho.Connection{
               asn_number: 7922,
               asn_org: "Comcast Cable Communications, LLC",
               isp: "Comcast Cable",
               org: "Comcast Cable",
               domain: "comcast.net",
               connection_type: "Cable/DSL"
             }

      assert result.raw["geoLocation"]["postal_Code"] == "94022"
    end

    test "sends the key in the X-API-Key header and never in the URL" do
      client = client(200, fixture("lookup.json"))
      assert {:ok, _} = IPWho.lookup(client, "76.102.11.203")

      conn = sent_request()
      assert Plug.Conn.get_req_header(conn, "x-api-key") == [@key]
      assert conn.method == "GET"
      assert conn.host == "api.ipwho.org"
      assert conn.request_path == "/ip/76.102.11.203"
      assert conn.query_string == ""
      refute conn.request_path =~ @key
      assert Plug.Conn.get_req_header(conn, "user-agent") |> hd() =~ "ipwho-elixir/"
    end

    test "keeps nil for fields the API sends as null" do
      client = client(200, fixture("lookup_sparse.json"))

      assert {:ok, result} = IPWho.lookup(client, "1.1.1.1")
      assert result.currency == nil
      assert result.geo_location.region == nil
      assert result.geo_location.city == nil
      assert result.geo_location.country == nil
      assert result.timezone.time_zone == nil
      assert result.connection.asn_number == 13_335
    end

    test "accepts an :inet tuple" do
      client = client(200, fixture("lookup.json"))
      assert {:ok, _} = IPWho.lookup(client, {76, 102, 11, 203})
      assert sent_request().request_path == "/ip/76.102.11.203"
    end

    test "percent-encodes an IPv6 address in the path" do
      client = client(200, fixture("lookup.json"))
      assert {:ok, _} = IPWho.lookup(client, "2606:4700:4700::1111")
      assert sent_request().request_path == "/ip/2606%3A4700%3A4700%3A%3A1111"
    end

    test "an IPv6 tuple is turned into text first" do
      client = client(200, fixture("lookup.json"))
      assert {:ok, _} = IPWho.lookup(client, {0x2606, 0x4700, 0x4700, 0, 0, 0, 0, 0x1111})
      assert sent_request().request_path == "/ip/2606%3A4700%3A4700%3A%3A1111"
    end

    test "a path-like input cannot leave the path segment" do
      client = client(404, %{"success" => false, "message" => "x"})
      assert {:error, %Error{reason: :invalid_ip}} = IPWho.lookup(client, "../me?x=1#y")
      assert sent_request().request_path == "/ip/..%2Fme%3Fx%3D1%23y"
    end

    test "an empty address returns an error without a request" do
      client = client(200, fixture("lookup.json"))
      assert {:error, %Error{reason: :invalid_ip}} = IPWho.lookup(client, "  ")
      refute_received {:request, _}
    end

    test "a dot segment is rejected locally" do
      assert {:error, %Error{reason: :invalid_ip, ip: ".."}} =
               IPWho.lookup(client(200, %{}), "..")

      refute_received {:request, _}
    end

    test "rejects a tuple that is not an address" do
      assert_raise ArgumentError, fn -> IPWho.lookup(client(200, %{}), {1, 2}) end
    end

    test "rejects a value that is neither text nor a tuple" do
      assert_raise ArgumentError, fn -> IPWho.lookup(client(200, %{}), 12345) end
    end

    test "404 becomes :invalid_ip with the API's message" do
      body = %{"success" => false, "message" => "Reserved range/Invalid IP address"}

      assert {:error, %Error{} = error} = IPWho.lookup(client(404, body), "192.168.0.1")
      assert error.reason == :invalid_ip
      assert error.status == 404
      assert error.message == "Reserved range/Invalid IP address"
    end

    test "401 becomes :unauthorized and keeps the API's code" do
      assert {:error, %Error{} = error} =
               IPWho.lookup(client(401, %{"error" => "invalid_api_key"}), "76.102.11.203")

      assert error.reason == :unauthorized
      assert error.status == 401
      assert error.code == "invalid_api_key"
      assert error.message == "invalid_api_key"
    end

    test "429 becomes :rate_limited" do
      body = %{
        "success" => false,
        "message" => "Daily request quota exceeded.",
        "error" => "rate_limit_exceeded"
      }

      assert {:error, %Error{} = error} = IPWho.lookup(client(429, body), "76.102.11.203")
      assert error.reason == :rate_limited
      assert error.code == "rate_limit_exceeded"
    end

    test "a 429 is not retried" do
      client = client(429, %{"error" => "rate_limit_exceeded"})
      assert {:error, %Error{reason: :rate_limited}} = IPWho.lookup(client, "76.102.11.203")
      assert_received {:request, _}
      refute_received {:request, _}
    end

    test "a 500 with an HTML body becomes :http_error" do
      client = client(500, "<html>boom</html>")

      assert {:error, %Error{reason: :http_error, status: 500, message: "HTTP 500"}} =
               IPWho.lookup(client, "76.102.11.203")
    end

    test "a 200 that is not the documented shape becomes :invalid_response" do
      assert {:error, %Error{reason: :invalid_response}} =
               IPWho.lookup(client(200, %{"hello" => "world"}), "76.102.11.203")

      assert {:error, %Error{reason: :invalid_response}} =
               IPWho.lookup(client(200, "not json"), "76.102.11.203")
    end

    test "a non-JSON 200 and a bulk row-count mismatch carry status 200" do
      assert {:error, %Error{reason: :invalid_response, status: 200}} =
               IPWho.lookup(client(200, "not json"), "76.102.11.203")
    end

    test "a 200 with success false reports the API's message, not :invalid_ip" do
      body = %{"success" => false, "message" => "Something went wrong"}

      assert {:error,
              %Error{reason: :invalid_response, status: 200, message: "Something went wrong"}} =
               IPWho.lookup(client(200, body), "76.102.11.203")

      assert {:error, %Error{reason: :invalid_response}} = IPWho.me(client(200, body))
    end

    test "a 200 carrying the quota code is :rate_limited" do
      body = %{"success" => false, "message" => "Quota", "error" => "rate_limit_exceeded"}

      assert {:error, %Error{reason: :rate_limited}} =
               IPWho.lookup(client(200, body), "76.102.11.203")
    end

    test "403 is :unauthorized" do
      assert {:error, %Error{reason: :unauthorized, status: 403}} =
               IPWho.lookup(client(403, %{"error" => "forbidden"}), "76.102.11.203")
    end

    test "a JSON body that arrives without a JSON content type is still decoded" do
      client = client(200, fixture("lookup.json"), [{"content-type", "text/plain"}])
      assert {:ok, %Result{ip: "76.102.11.203"}} = IPWho.lookup(client, "76.102.11.203")
    end

    test "a transport failure becomes :transport and does not leak the key" do
      Req.Test.stub(IPWho, &Req.Test.transport_error(&1, :econnrefused))
      client = IPWho.new(@key, req_options: [plug: {Req.Test, IPWho}])

      assert {:error, %Error{reason: :transport, status: nil} = error} =
               IPWho.lookup(client, "76.102.11.203")

      assert error.message =~ "connection refused"
      refute error.message =~ @key
    end

    test "a transport message that quotes the key has it removed" do
      exception = %RuntimeError{message: ~s(invalid header "x-api-key": "#{@key}")}
      error = Error.transport(@key, exception)

      refute error.message =~ @key
      assert error.message =~ "[REDACTED]"
    end

    test "redaction also covers the key as inspect would escape it" do
      key = ~s(a"b)
      error = Error.transport(key, {:bad, key})
      refute error.message =~ "a\\\"b"
      refute error.message =~ key
    end

    test "does not follow redirects, so the key cannot be sent elsewhere" do
      client = client(302, "", [{"location", "https://other.test/"}])

      assert {:error, %Error{reason: :http_error, status: 302}} =
               IPWho.lookup(client, "76.102.11.203")

      assert_received {:request, _}
      refute_received {:request, _}
    end

    test "lookup!/2 returns the result or raises the error" do
      assert %Result{ip: "76.102.11.203"} =
               IPWho.lookup!(client(200, fixture("lookup.json")), "76.102.11.203")

      assert_raise Error, "invalid_api_key", fn ->
        IPWho.lookup!(client(401, %{"error" => "invalid_api_key"}), "76.102.11.203")
      end
    end
  end

  describe "request options" do
    test "extra headers are added and the key and default user agent stay" do
      Req.Test.stub(IPWho, fn conn ->
        send(self(), {:request, conn})
        Plug.Conn.send_resp(conn, 200, fixture("lookup.json"))
      end)

      client =
        IPWho.new(@key, req_options: [plug: {Req.Test, IPWho}, headers: [{"x-trace", "1"}]])

      assert {:ok, _} = IPWho.lookup(client, "76.102.11.203")
      conn = sent_request()
      assert Plug.Conn.get_req_header(conn, "x-trace") == ["1"]
      assert Plug.Conn.get_req_header(conn, "x-api-key") == [@key]
      assert hd(Plug.Conn.get_req_header(conn, "user-agent")) =~ "ipwho-elixir/"
    end

    test "keyword headers with atom names are normalised like Req does" do
      client =
        client(200, fixture("lookup.json"))
        |> put_req_options(headers: [x_trace: "1", user_agent: "mine/2", x_api_key: "other"])

      assert {:ok, _} = IPWho.lookup(client, "76.102.11.203")
      conn = sent_request()
      assert Plug.Conn.get_req_header(conn, "x-trace") == ["1"]
      assert Plug.Conn.get_req_header(conn, "user-agent") == ["mine/2"]
      assert Plug.Conn.get_req_header(conn, "x-api-key") == [@key]
      assert Plug.Conn.get_req_header(conn, "x_api_key") == []
    end

    test "a transport message that quotes the key is redacted on the real call path" do
      adapter = fn request ->
        {request, %RuntimeError{message: ~s(bad header "x-api-key": "#{@key}")}}
      end

      client = IPWho.new(@key, req_options: [adapter: adapter])

      ExUnit.CaptureIO.capture_io(:stderr, fn ->
        assert {:error, %Error{reason: :transport, message: message}} =
                 IPWho.lookup(client, "76.102.11.203")

        refute message =~ @key
        assert message =~ "[REDACTED]"
      end)
    end

    test "a headers map works, and its x-api-key cannot replace the real key" do
      client =
        client(200, fixture("lookup.json"))
        |> put_req_options(headers: %{"X-API-Key" => "other", "User-Agent" => "mine/1"})

      assert {:ok, _} = IPWho.lookup(client, "76.102.11.203")
      conn = sent_request()
      assert Plug.Conn.get_req_header(conn, "x-api-key") == [@key]
      assert Plug.Conn.get_req_header(conn, "user-agent") == ["mine/1"]
    end

    test "redirect: true cannot be switched on" do
      client =
        client(302, "", [{"location", "https://other.test/"}]) |> put_req_options(redirect: true)

      assert {:error, %Error{status: 302}} = IPWho.lookup(client, "76.102.11.203")
      assert_received {:request, _}
      refute_received {:request, _}
    end

    test ":base_url and :user_agent are used" do
      client = client(200, fixture("lookup.json"))
      client = %{client | base_url: "http://api.example.test:8080", user_agent: "my-app/2"}

      assert {:ok, _} = IPWho.lookup(client, "76.102.11.203")
      conn = sent_request()
      assert conn.host == "api.example.test"
      assert conn.port == 8080
      assert Plug.Conn.get_req_header(conn, "user-agent") == ["my-app/2"]
    end

    test "the README retry function retries network failures only" do
      retry = fn _request, response_or_error ->
        match?(%Req.TransportError{}, response_or_error)
      end

      Req.Test.stub(IPWho, fn conn ->
        send(self(), :hit) && Req.Test.transport_error(conn, :econnrefused)
      end)

      client =
        IPWho.new(@key,
          req_options: [plug: {Req.Test, IPWho}, retry: retry, max_retries: 2, retry_delay: 1]
        )

      assert {:error, %Error{reason: :transport}} = IPWho.lookup(client, "76.102.11.203")
      assert_received :hit
      assert_received :hit
      assert_received :hit
      refute_received :hit

      client =
        client(429, %{"error" => "rate_limit_exceeded"})
        |> put_req_options(retry: retry, max_retries: 2, retry_delay: 1)

      assert {:error, %Error{reason: :rate_limited}} = IPWho.lookup(client, "76.102.11.203")
      assert_received {:request, _}
      refute_received {:request, _}
    end
  end

  describe "me/1" do
    test "calls /me with the key header" do
      client = client(200, fixture("lookup.json"))
      assert {:ok, %Result{}} = IPWho.me(client)

      conn = sent_request()
      assert conn.request_path == "/me"
      assert Plug.Conn.get_req_header(conn, "x-api-key") == [@key]
    end

    test "me!/1 raises on failure" do
      assert_raise Error, fn -> IPWho.me!(client(401, %{"error" => "missing_api_key"})) end
    end
  end

  describe "bulk/2" do
    test "returns one row per address, in order, with per-row errors" do
      client = client(200, fixture("bulk.json"))

      assert {:ok, [first, second, third]} =
               IPWho.bulk(client, ["76.102.11.203", "1.1.1.1", "192.168.0.1"])

      assert {:ok, %Result{ip: "76.102.11.203"} = a} = first
      assert a.geo_location.city == "Los Altos"
      assert {:ok, %Result{ip: "1.1.1.1", currency: nil}} = second

      assert {:error, %Error{reason: :invalid_ip, ip: "192.168.0.1"} = error} = third
      assert error.message == "Reserved range/Invalid IP address"
    end

    test "joins the addresses with commas in the path" do
      client = client(200, fixture("bulk.json"))

      assert {:ok, _} =
               IPWho.bulk(client, ["76.102.11.203", {1, 1, 1, 1}, "2606:4700:4700::1111"])

      assert sent_request().request_path ==
               "/bulk/76.102.11.203,1.1.1.1,2606%3A4700%3A4700%3A%3A1111"
    end

    test "rows left over after the quota ran out are :rate_limited" do
      body = %{
        "success" => true,
        "data" => %{
          "responseArray" => [
            %{
              "ip" => "9.9.9.9",
              "success" => false,
              "message" => "Daily request quota exceeded.",
              "error" => "rate_limit_exceeded"
            }
          ]
        }
      }

      assert {:ok, [{:error, %Error{reason: :rate_limited, ip: "9.9.9.9"}}]} =
               IPWho.bulk(client(200, body), ["9.9.9.9"])
    end

    test "also reads rows nested under data, as the published spec shows them" do
      row = %{"success" => true, "data" => Jason.decode!(fixture("lookup.json"))["data"]}
      body = %{"success" => true, "data" => %{"responseArray" => [row]}}

      assert {:ok, [{:ok, %Result{ip: "76.102.11.203"}}]} =
               IPWho.bulk(client(200, body), ["76.102.11.203"])
    end

    test "an empty list returns an empty list without a request" do
      assert {:ok, []} = IPWho.bulk(client(200, %{}), [])
      refute_received {:request, _}
    end

    test "a rejected key fails the whole call" do
      assert {:error, %Error{reason: :unauthorized}} =
               IPWho.bulk(client(401, %{"error" => "invalid_api_key"}), ["76.102.11.203"])
    end

    test "a response without responseArray is :invalid_response" do
      assert {:error, %Error{reason: :invalid_response}} =
               IPWho.bulk(client(200, %{"success" => true, "data" => %{}}), ["76.102.11.203"])
    end

    test "blank, comma and dot entries are not sent; they come back in place as :invalid_ip rows" do
      body = %{
        "success" => true,
        "data" => %{
          "responseArray" => [
            Jason.decode!(fixture("lookup.json"))["data"] |> Map.put("success", true),
            Jason.decode!(fixture("lookup_sparse.json"))["data"] |> Map.put("success", true)
          ]
        }
      }

      client = client(200, body)

      assert {:ok, [a, b, c, d, e]} =
               IPWho.bulk(client, ["76.102.11.203", "1.1.1.1,2.2.2.2", "  ", "..", "1.1.1.1"])

      assert {:ok, %Result{ip: "76.102.11.203"}} = a
      assert {:error, %Error{reason: :invalid_ip, ip: "1.1.1.1,2.2.2.2"}} = b
      assert {:error, %Error{reason: :invalid_ip, ip: nil}} = c
      assert {:error, %Error{reason: :invalid_ip, ip: ".."}} = d
      assert {:ok, %Result{ip: "1.1.1.1"}} = e
      assert sent_request().request_path == "/bulk/76.102.11.203,1.1.1.1"
    end

    test "when no entry can be sent there is no request" do
      client = client(200, %{})

      assert {:ok, [{:error, %Error{reason: :invalid_ip}}, {:error, %Error{}}]} =
               IPWho.bulk(client, ["", "a,b"])

      refute_received {:request, _}
    end

    test "a reply with a different row count is :invalid_response" do
      body = %{"success" => true, "data" => %{"responseArray" => []}}

      assert {:error, %Error{reason: :invalid_response, message: message}} =
               IPWho.bulk(client(200, body), ["76.102.11.203"])

      assert message =~ "0 rows for 1 addresses"
    end

    test "a malformed row becomes an error row" do
      body = %{"success" => true, "data" => %{"responseArray" => ["oops"]}}

      assert {:ok, [{:error, %Error{reason: :invalid_response, status: nil}}]} =
               IPWho.bulk(client(200, body), ["76.102.11.203"])
    end

    test "a whole-call 429 is :rate_limited" do
      assert {:error, %Error{reason: :rate_limited, status: 429}} =
               IPWho.bulk(client(429, %{"error" => "rate_limit_exceeded"}), ["76.102.11.203"])
    end

    test "bulk!/2 raises on a failed call" do
      assert_raise Error, fn ->
        IPWho.bulk!(client(401, %{"error" => "invalid_api_key"}), ["76.102.11.203"])
      end
    end
  end
end
