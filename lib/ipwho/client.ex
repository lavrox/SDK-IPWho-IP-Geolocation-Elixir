defmodule IPWho.Client do
  @moduledoc """
  Holds the API key and request settings. Build one with `IPWho.new/2`.

  The API key is sent in the `X-API-Key` request header, never in the URL, and
  `inspect/1` hides it.
  """

  @enforce_keys [:api_key]
  defstruct [
    :api_key,
    base_url: "https://api.ipwho.org",
    receive_timeout: 30_000,
    user_agent: nil,
    req_options: []
  ]

  @type t :: %__MODULE__{
          api_key: String.t(),
          base_url: String.t(),
          receive_timeout: non_neg_integer(),
          user_agent: String.t() | nil,
          req_options: keyword()
        }

  defimpl Inspect do
    def inspect(client, _opts) do
      "#IPWho.Client<base_url: #{client.base_url}, api_key: [REDACTED]>"
    end
  end
end
