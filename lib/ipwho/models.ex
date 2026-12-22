defmodule IPWho.GeoLocation do
  @moduledoc """
  Where an IP address is located.

  Every field can be `nil`; `:region` and `:city` can be. `:is_in_eu` is not a
  reliable answer when `:country` is `nil`. `:accuracy_radius` is a distance in
  kilometres.
  """

  defstruct [
    :continent,
    :continent_code,
    :country,
    :country_code,
    :capital,
    :region,
    :region_code,
    :city,
    :postal_code,
    :dial_code,
    :is_in_eu,
    :latitude,
    :longitude,
    :accuracy_radius
  ]

  @type t :: %__MODULE__{
          continent: String.t() | nil,
          continent_code: String.t() | nil,
          country: String.t() | nil,
          country_code: String.t() | nil,
          capital: String.t() | nil,
          region: String.t() | nil,
          region_code: String.t() | nil,
          city: String.t() | nil,
          postal_code: String.t() | nil,
          dial_code: String.t() | nil,
          is_in_eu: boolean() | nil,
          latitude: number() | nil,
          longitude: number() | nil,
          accuracy_radius: number() | nil
        }

  @doc false
  def from_map(%{} = m) do
    %__MODULE__{
      continent: m["continent"],
      continent_code: m["continentCode"],
      country: m["country"],
      country_code: m["countryCode"],
      capital: m["capital"],
      region: m["region"],
      region_code: m["regionCode"],
      city: m["city"],
      postal_code: m["postal_Code"],
      dial_code: m["dial_code"],
      is_in_eu: m["is_in_eu"],
      latitude: m["latitude"],
      longitude: m["longitude"],
      accuracy_radius: m["accuracy_radius"]
    }
  end

  def from_map(_), do: nil
end

defmodule IPWho.Timezone do
  @moduledoc """
  The time zone of an IP address's location.

  `:offset` is in seconds from UTC. Fields can be `nil` when the location is unknown.
  """

  defstruct [:time_zone, :abbr, :offset, :is_dst, :utc, :current_time]

  @type t :: %__MODULE__{
          time_zone: String.t() | nil,
          abbr: String.t() | nil,
          offset: number() | nil,
          is_dst: boolean() | nil,
          utc: String.t() | nil,
          current_time: String.t() | nil
        }

  @doc false
  def from_map(%{} = m) do
    %__MODULE__{
      time_zone: m["time_zone"],
      abbr: m["abbr"],
      offset: m["offset"],
      is_dst: m["is_dst"],
      utc: m["utc"],
      current_time: m["current_time"]
    }
  end

  def from_map(_), do: nil
end

defmodule IPWho.Flag do
  @moduledoc """
  The flag of the country an IP address is located in. Fields can be `nil`.
  """

  defstruct [:flag_icon, :flag_unicode]

  @type t :: %__MODULE__{flag_icon: String.t() | nil, flag_unicode: String.t() | nil}

  @doc false
  def from_map(%{} = m) do
    %__MODULE__{flag_icon: m["flag_Icon"], flag_unicode: m["flag_unicode"]}
  end

  def from_map(_), do: nil
end

defmodule IPWho.Currency do
  @moduledoc """
  The main currency of the country an IP address is located in.

  The whole struct is `nil` on `IPWho.Result` for some addresses, such as `1.1.1.1`.
  """

  defstruct [:code, :symbol, :name, :name_plural]

  @type t :: %__MODULE__{
          code: String.t() | nil,
          symbol: String.t() | nil,
          name: String.t() | nil,
          name_plural: String.t() | nil
        }

  @doc false
  def from_map(%{} = m) do
    %__MODULE__{
      code: m["code"],
      symbol: m["symbol"],
      name: m["name"],
      name_plural: m["name_plural"]
    }
  end

  def from_map(_), do: nil
end

defmodule IPWho.Connection do
  @moduledoc """
  The network an IP address belongs to.

  `:connection_type` is one of `"Cable/DSL"`, `"Cellular"`, `"Corporate"` or
  `"Satellite"`, or `nil` when the network database has no answer. Cloud and
  hosting networks show as `"Corporate"`, which also covers offices and VPNs,
  so treat the field as a description of the network, nothing more.
  """

  defstruct [:asn_number, :asn_org, :isp, :org, :domain, :connection_type]

  @type t :: %__MODULE__{
          asn_number: non_neg_integer() | nil,
          asn_org: String.t() | nil,
          isp: String.t() | nil,
          org: String.t() | nil,
          domain: String.t() | nil,
          connection_type: String.t() | nil
        }

  @doc false
  def from_map(%{} = m) do
    %__MODULE__{
      asn_number: m["asn_number"],
      asn_org: m["asn_org"],
      isp: m["isp"],
      org: m["org"],
      domain: m["domain"],
      connection_type: m["connection_type"]
    }
  end

  def from_map(_), do: nil
end

defmodule IPWho.Result do
  @moduledoc """
  The answer for one IP address.

  The location and network sections are structs; `:currency` is `nil` for some
  addresses, and any section would be `nil` if the API left it out, so check
  before reading deeper. `:raw` holds the decoded JSON for the address exactly as the API
  sent it (string keys, original key names), so any field this package does not
  model is still reachable.
  """

  alias IPWho.{Connection, Currency, Flag, GeoLocation, Timezone}

  defstruct [:ip, :geo_location, :timezone, :flag, :currency, :connection, :raw]

  @type t :: %__MODULE__{
          ip: String.t() | nil,
          geo_location: GeoLocation.t() | nil,
          timezone: Timezone.t() | nil,
          flag: Flag.t() | nil,
          currency: Currency.t() | nil,
          connection: Connection.t() | nil,
          raw: map()
        }

  @doc false
  def from_map(%{} = data) do
    %__MODULE__{
      ip: data["ip"],
      geo_location: GeoLocation.from_map(data["geoLocation"]),
      timezone: Timezone.from_map(data["timezone"]),
      flag: Flag.from_map(data["flag"]),
      currency: Currency.from_map(data["currency"]),
      connection: Connection.from_map(data["connection"]),
      raw: data
    }
  end
end
