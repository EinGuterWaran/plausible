defmodule PlausiblePlus.JSONList do
  @moduledoc "Plausible Plus: a JSON array stored in a jsonb column."
  use Ecto.Type

  def type, do: :map

  def cast(list) when is_list(list), do: {:ok, Enum.map(list, &stringify/1)}
  def cast(_), do: :error

  def load(list) when is_list(list), do: {:ok, list}
  def load(_), do: :error

  def dump(list) when is_list(list), do: {:ok, list}
  def dump(_), do: :error

  defp stringify(map) when is_map(map), do: Map.new(map, fn {k, v} -> {to_string(k), v} end)
  defp stringify(other), do: other
end
