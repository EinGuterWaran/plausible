defmodule PlausiblePlus.GeoPoints do
  @moduledoc """
  Plausible Plus: coordinates for the globe.

  Plausible stores the GeoNames id of a visitor's city, never the position itself.
  `priv/plausible_plus/cities.bin` maps those ids to rounded city coordinates (8 bytes per
  city: id as uint32, latitude and longitude * 100 as int16, sorted by id). When the city is
  unknown, the largest city of the country is used and the point is marked as approximate.

  Data: GeoNames (CC BY 4.0), cities with more than 1,000 inhabitants.
  """

  @record 8

  @doc "Returns `{lat, lng, :city | :country}` or `nil`."
  def locate(city_geoname_id, country_code) do
    with nil <- city(city_geoname_id), do: country(country_code)
  end

  def city(id) when is_integer(id) and id > 0 do
    bin = cities()

    case search(bin, id, 0, div(byte_size(bin), @record) - 1) do
      {lat, lng} -> {lat, lng, :city}
      nil -> nil
    end
  end

  def city(_), do: nil

  def country(code) when is_binary(code) do
    case Map.get(countries(), code) do
      {lat, lng} -> {lat, lng, :country}
      nil -> nil
    end
  end

  def country(_), do: nil

  defp search(_bin, _id, low, high) when low > high, do: nil

  defp search(bin, id, low, high) do
    mid = div(low + high, 2)

    <<found::unsigned-32, lat::signed-16, lng::signed-16>> =
      binary_part(bin, mid * @record, @record)

    cond do
      found == id -> {lat / 100, lng / 100}
      found < id -> search(bin, id, mid + 1, high)
      true -> search(bin, id, low, mid - 1)
    end
  end

  defp cities, do: cached(:cities, fn -> File.read!(path("cities.bin")) end)

  defp countries do
    cached(:countries, fn ->
      "countries.csv"
      |> path()
      |> File.read!()
      |> String.split("\n", trim: true)
      |> Map.new(fn line ->
        [code, lat, lng] = String.split(line, ",")
        {code, {String.to_float(lat), String.to_float(lng)}}
      end)
    end)
  end

  defp cached(name, load) do
    key = {__MODULE__, name}

    with nil <- :persistent_term.get(key, nil) do
      value = load.()
      :persistent_term.put(key, value)
      value
    end
  end

  defp path(file), do: Application.app_dir(:plausible, ["priv", "plausible_plus", file])
end
