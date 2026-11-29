defmodule PlausiblePlus.Revenue do
  @moduledoc """
  Plausible Plus: revenue for the Community Edition.

  Ingestion: stores the `revenue` sent by the tracker
  (`plausible("Purchase", {revenue: {amount: 99.5, currency: "EUR"}})`) in the
  event's revenue columns. There is no currency conversion: the reporting amount is
  the amount in the currency it was sent in.

  Reporting: sums revenue per currency, broken down by goal, source, channel, etc.
  Revenue sent as custom properties `revenue` and `currency` is counted too.
  """

  alias Plausible.ClickhouseRepo

  # ---------- Ingestion ----------

  @doc "Reads `$` / `revenue` from the request body into the request changeset"
  def put_revenue_source(changeset, %{} = body) do
    raw = Map.get(body, "$") || Map.get(body, "revenue")

    case parse(raw) do
      {:ok, revenue} -> Ecto.Changeset.put_change(changeset, :revenue_source, revenue)
      :error -> changeset
    end
  end

  def put_revenue_source(changeset, _body), do: changeset

  @doc "Event attributes for the ClickHouse event row"
  def event_attrs(%{request: %{revenue_source: %{amount: amount, currency: currency}}}) do
    %{
      revenue_source_amount: amount,
      revenue_source_currency: currency,
      revenue_reporting_amount: amount,
      revenue_reporting_currency: currency
    }
  end

  def event_attrs(_event), do: %{}

  defp parse(raw) when is_binary(raw) do
    case Jason.decode(raw) do
      {:ok, decoded} -> parse(decoded)
      _ -> :error
    end
  end

  defp parse(%{} = raw) do
    currency = raw |> Map.get("currency", "") |> to_string() |> String.trim() |> String.upcase()

    with true <- Regex.match?(~r/^[A-Z]{3}$/, currency),
         {:ok, amount} <- parse_amount(Map.get(raw, "amount")),
         true <- Decimal.gt?(amount, 0) or Decimal.eq?(amount, 0) do
      {:ok, %{amount: Decimal.round(amount, 3), currency: currency}}
    else
      _ -> :error
    end
  end

  defp parse(_), do: :error

  defp parse_amount(n) when is_integer(n), do: {:ok, Decimal.new(n)}
  defp parse_amount(n) when is_float(n), do: {:ok, Decimal.from_float(n)}

  defp parse_amount(n) when is_binary(n) do
    case Decimal.parse(String.replace(String.trim(n), ",", ".")) do
      {d, ""} -> {:ok, d}
      _ -> :error
    end
  end

  defp parse_amount(_), do: :error

  # ---------- Reporting ----------

  @breakdowns %{
    "goal" => "name",
    "source" => "if(referrer_source = '', 'Direct / None', referrer_source)",
    "channel" => "if(acquisition_channel = '', 'Direct', acquisition_channel)",
    "utm_campaign" => "if(utm_campaign = '', '(none)', utm_campaign)",
    "page" => "pathname",
    "country" => "if(country_code IN ('', '\\0\\0', 'ZZ'), 'Unknown', country_code)"
  }

  def breakdowns, do: Map.keys(@breakdowns)

  @doc """
  Revenue for a site in a UTC time range. Returns totals per currency and rows
  for the chosen breakdown.
  """
  def report(site, %DateTime{} = from, %DateTime{} = to, breakdown \\ "goal", limit \\ 100) do
    key = Map.get(@breakdowns, breakdown, @breakdowns["goal"])

    base = """
    SELECT #{key} AS key, currency, amount FROM (
      SELECT *,
        if(revenue_reporting_amount IS NOT NULL, revenue_reporting_currency,
           upper(`meta.value`[indexOf(`meta.key`, 'currency')])) AS currency,
        if(revenue_reporting_amount IS NOT NULL, toDecimal64(revenue_reporting_amount, 3),
           toDecimal64OrNull(replaceAll(`meta.value`[indexOf(`meta.key`, 'revenue')], ',', '.'), 3)) AS amount
      FROM events_v2
      WHERE site_id = {$0:UInt64}
        AND timestamp >= toDateTime({$1:String}, 'UTC') AND timestamp <= toDateTime({$2:String}, 'UTC')
        AND name NOT IN ('pageview', 'engagement')
        AND (revenue_reporting_amount IS NOT NULL OR has(`meta.key`, 'revenue'))
    ) WHERE amount IS NOT NULL AND currency != ''
    """

    params = [site.id, format_dt(from), format_dt(to)]

    {:ok, %{rows: rows}} =
      ClickhouseRepo.query(
        "SELECT key, currency, count() AS conversions, toFloat64(sum(amount)) AS revenue FROM (#{base}) GROUP BY key, currency ORDER BY revenue DESC LIMIT #{limit}",
        params
      )

    {:ok, %{rows: totals}} =
      ClickhouseRepo.query(
        "SELECT currency, count() AS conversions, toFloat64(sum(amount)) AS revenue FROM (#{base}) GROUP BY currency ORDER BY revenue DESC",
        params
      )

    %{
      breakdown: breakdown,
      totals:
        Enum.map(totals, fn [currency, conversions, revenue] ->
          %{
            currency: currency,
            conversions: conversions,
            revenue: round2(revenue),
            average: round2(revenue / conversions)
          }
        end),
      rows:
        Enum.map(rows, fn [key, currency, conversions, revenue] ->
          %{
            name: key,
            currency: currency,
            conversions: conversions,
            revenue: round2(revenue),
            average: round2(revenue / conversions)
          }
        end)
    }
  end

  defp round2(n), do: Float.round(n * 1.0, 2)

  defp format_dt(dt),
    do: dt |> DateTime.shift_zone!("Etc/UTC") |> Calendar.strftime("%Y-%m-%d %H:%M:%S")
end
