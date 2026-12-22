defmodule IPWho.Error do
  @moduledoc """
  The error returned (as `{:error, %IPWho.Error{}}`) when a request fails.

  `reason` is one of:

    * `:invalid_ip` - the API answered 404 (for example a private or reserved
      address, or text that is not an IP address), or the entry was rejected
      before sending (blank, holding a comma, or a dot segment)
    * `:unauthorized` - the API key is missing or was rejected (HTTP 401 or 403)
    * `:rate_limited` - the daily request quota is used up (HTTP 429)
    * `:http_error` - any other non-2xx status
    * `:invalid_response` - the reply was not the JSON shape the API documents
    * `:transport` - the request never got an answer (timeout, DNS, TLS, ...)

  Other fields:

    * `:message` - a readable description
    * `:status` - the HTTP status, or `nil` for `:transport`, for rows of a bulk lookup
      and for addresses rejected before a request was sent
    * `:code` - the API's machine-readable code when it sends one, such as
      `"invalid_api_key"` or `"rate_limit_exceeded"`
    * `:ip` - the address involved: set on failed rows of a bulk lookup and on
      addresses rejected before sending, `nil` for a blank entry

  The struct is also an exception, so `IPWho.lookup!/2`, `IPWho.me!/1` and `IPWho.bulk!/2` raise it.
  """

  defexception [:reason, :message, :status, :code, :ip]

  @type reason ::
          :invalid_ip
          | :unauthorized
          | :rate_limited
          | :http_error
          | :invalid_response
          | :transport

  @type t :: %__MODULE__{
          reason: reason(),
          message: String.t(),
          status: non_neg_integer() | nil,
          code: String.t() | nil,
          ip: String.t() | nil
        }

  @doc false
  @spec from_http(non_neg_integer(), term()) :: t()
  def from_http(status, body) do
    code = field(body, "error")
    message = field(body, "message") || code || "HTTP #{status}"

    %__MODULE__{
      reason: reason_for(status),
      message: message,
      status: status,
      code: code
    }
  end

  # One failed row of a bulk reply.
  @doc false
  @spec from_row(map()) :: t()
  def from_row(row) when is_map(row) do
    code = text(row["error"])
    message = text(row["message"]) || code || "Lookup failed"

    %__MODULE__{
      reason: if(code == "rate_limit_exceeded", do: :rate_limited, else: :invalid_ip),
      message: message,
      status: nil,
      code: code,
      ip: text(row["ip"])
    }
  end

  # A reply with a 2xx status that is not the documented success shape.
  @doc false
  @spec from_body(non_neg_integer(), map(), String.t()) :: t()
  def from_body(status, body, fallback) when is_map(body) do
    code = text(body["error"])

    %__MODULE__{
      reason: if(code == "rate_limit_exceeded", do: :rate_limited, else: :invalid_response),
      message: text(body["message"]) || code || fallback,
      status: status,
      code: code
    }
  end

  @doc false
  @spec invalid_response(String.t()) :: t()
  def invalid_response(message) do
    %__MODULE__{reason: :invalid_response, message: message, status: 200}
  end

  # The key is removed from the message as a second barrier; Mint can quote a header value.
  @doc false
  @spec transport(String.t(), term()) :: t()
  def transport(api_key, %{__exception__: true} = exception) do
    %__MODULE__{reason: :transport, message: redact(Exception.message(exception), api_key)}
  end

  def transport(api_key, other) do
    %__MODULE__{reason: :transport, message: redact("Request failed: #{inspect(other)}", api_key)}
  end

  defp redact(message, api_key) do
    escaped = api_key |> inspect() |> String.slice(1..-2//1)

    message
    |> String.replace(api_key, "[REDACTED]")
    |> String.replace(escaped, "[REDACTED]")
  end

  defp reason_for(404), do: :invalid_ip
  defp reason_for(status) when status in [401, 403], do: :unauthorized
  defp reason_for(429), do: :rate_limited
  defp reason_for(_), do: :http_error

  defp field(%{} = body, key), do: text(body[key])
  defp field(_, _), do: nil

  defp text(value) when is_binary(value) and value != "", do: value
  defp text(_), do: nil
end
