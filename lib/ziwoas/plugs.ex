defmodule Ziwoas.Plugs do
  @moduledoc false
  import Ecto.Query

  alias Ziwoas.Clock

  alias Ziwoas.Plugs.{
    Aggregator,
    DailyTotal,
    EnergyDeltas,
    Measurement,
    Roster,
    Sample,
    Sample5min
  }

  alias Ziwoas.Plugs.State
  alias Ziwoas.Repo

  @topic inspect(__MODULE__)
  @aggregated_topic @topic <> ":aggregated"
  @rank_days 30

  @spec subscribe() :: :ok | {:error, term}
  def subscribe, do: Phoenix.PubSub.subscribe(Ziwoas.PubSub, @topic)

  @spec subscribe(:aggregated) :: :ok | {:error, term}
  def subscribe(:aggregated), do: Phoenix.PubSub.subscribe(Ziwoas.PubSub, @aggregated_topic)

  @spec notify_live([map]) :: :ok
  def notify_live(deltas) do
    broadcast(:live, deltas)
    :ok
  end

  defp broadcast(:aggregated, date),
    do: Phoenix.PubSub.broadcast(Ziwoas.PubSub, @aggregated_topic, {:aggregated, date})

  defp broadcast(event, payload),
    do: Phoenix.PubSub.broadcast(Ziwoas.PubSub, @topic, {event, payload})

  @spec record_sample(String.t(), integer, float, float) :: :ok | :duplicate
  def record_sample(plug_id, ts, apower_w, aenergy_wh) do
    sample = %{plug_id: plug_id, ts: ts, apower_w: apower_w, aenergy_wh: aenergy_wh}

    case Repo.insert_all(Sample, [sample], on_conflict: :nothing) do
      {1, _} -> :ok
      {0, _} -> :duplicate
    end
  end

  @doc "Stores the plug's relay output; true when it changed."
  @spec record_output(String.t(), boolean) :: boolean
  def record_output(plug_id, output) when is_boolean(output) do
    now = Clock.now()
    row = %{plug_id: plug_id, output: output, inserted_at: now, updated_at: now}

    changed =
      from(s in State,
        where: s.output != ^output,
        update: [set: [output: ^output, updated_at: ^now]]
      )

    {count, _} = Repo.insert_all(State, [row], on_conflict: changed, conflict_target: :plug_id)
    count == 1
  end

  @spec states([String.t()]) :: %{String.t() => State.t()}
  def states(plug_ids) do
    from(s in State, where: s.plug_id in ^plug_ids)
    |> Repo.all()
    |> Map.new(&{&1.plug_id, &1})
  end

  @spec latest_measurements([String.t()], DateTime.t(), number) :: %{
          String.t() => Measurement.t()
        }
  def latest_measurements(
        plug_ids,
        %DateTime{} = now,
        offline_after_s \\ Measurement.offline_after_s()
      ) do
    samples = latest_samples(plug_ids)
    now_s = DateTime.to_unix(now, :microsecond) / 1_000_000

    Map.new(plug_ids, fn plug_id ->
      sample = samples[plug_id]
      last_seen_ts = sample && sample.ts

      {plug_id,
       %Measurement{
         plug_id: plug_id,
         watt: sample && sample.apower_w && sample.apower_w * 1.0,
         last_seen_ts: last_seen_ts,
         offline: is_nil(last_seen_ts) or now_s - last_seen_ts > offline_after_s
       }}
    end)
  end

  defp latest_samples([]), do: %{}

  defp latest_samples(plug_ids) do
    newest =
      from s in Sample,
        where: s.plug_id in ^plug_ids,
        group_by: s.plug_id,
        select: %{plug_id: s.plug_id, ts: max(s.ts)}

    from(s in Sample,
      join: n in subquery(newest),
      on: n.plug_id == s.plug_id and n.ts == s.ts,
      select: %{plug_id: s.plug_id, ts: s.ts, apower_w: s.apower_w}
    )
    |> Repo.all()
    |> Map.new(&{&1.plug_id, &1})
  end

  @spec latest_sample_ts([String.t()], integer, integer) :: integer | nil
  def latest_sample_ts([], _start_ts, _end_ts), do: nil

  def latest_sample_ts(plug_ids, start_ts, end_ts) do
    Repo.one(
      from s in Sample,
        where: s.plug_id in ^plug_ids and s.ts >= ^start_ts and s.ts < ^end_ts,
        select: max(s.ts)
    )
  end

  @doc "Implausible counter steps count nothing, nor a producer's while it draws power."
  @spec energy_wh([String.t()], integer, integer, [String.t()]) :: float
  def energy_wh(plug_ids, start_ts, end_ts, producers \\ [])
  def energy_wh([], _start_ts, _end_ts, _producers), do: 0.0

  def energy_wh(plug_ids, start_ts, end_ts, producers) do
    query =
      from d in subquery(EnergyDeltas.query(start_ts, end_ts, plug_ids, producers)),
        select: sum(d.delta_wh)

    (Repo.one(query) || 0) * 1.0
  end

  @spec mean_power([String.t()], integer, integer, pos_integer) :: [
          {String.t(), integer, float | nil}
        ]
  def mean_power([], _start_ts, _end_ts, _bucket_seconds), do: []

  def mean_power(plug_ids, start_ts, end_ts, bucket_seconds) when is_integer(bucket_seconds) do
    bucketed =
      from s in Sample,
        where: s.plug_id in ^plug_ids and s.ts >= ^start_ts and s.ts < ^end_ts,
        select: %{
          plug_id: s.plug_id,
          bucket_ts: fragment("(? / ?) * ?", s.ts, ^bucket_seconds, ^bucket_seconds),
          apower_w: s.apower_w
        }

    from(b in subquery(bucketed),
      group_by: [b.plug_id, b.bucket_ts],
      select: {b.plug_id, b.bucket_ts, avg(b.apower_w)}
    )
    |> Repo.all()
  end

  @spec samples_5min(integer, integer) :: [Sample5min.t()]
  def samples_5min(start_ts, end_ts) do
    Repo.all(
      from s in Sample5min,
        where: s.bucket_ts >= ^start_ts and s.bucket_ts < ^end_ts,
        order_by: s.bucket_ts
    )
  end

  @spec five_minute_energy([String.t()], DateTime.t(), DateTime.t()) :: [{integer, float}]
  def five_minute_energy([], _from, _to), do: []

  def five_minute_energy(plug_ids, %DateTime{} = from, %DateTime{} = to) do
    {from_ts, to_ts} = {DateTime.to_unix(from), DateTime.to_unix(to)}

    Repo.all(
      from s in Sample5min,
        where: s.plug_id in ^plug_ids and s.bucket_ts >= ^from_ts and s.bucket_ts < ^to_ts,
        select: {s.bucket_ts, s.energy_delta_wh}
    )
  end

  @spec daily_totals(Date.t(), Date.t(), [String.t()] | nil) :: [DailyTotal.t()]
  def daily_totals(%Date{} = first, %Date{} = last, plug_ids \\ nil) do
    from(d in DailyTotal, where: d.date >= ^first and d.date <= ^last, order_by: d.date)
    |> where_plugs(plug_ids)
    |> Repo.all()
  end

  @doc """
  The consumers' ids by their energy in the #{@rank_days} days up to the newest aggregated day
  before `today`, most first, so the order changes once a night, with the aggregation. Ties keep
  config order; consumers without a daily total in the window follow, in config order.
  """
  @spec consumer_rank(Roster.t() | [Ziwoas.Plugs.Plug.t()], Date.t()) :: [String.t()]
  def consumer_rank(plugs, %Date{} = today) do
    ids = plugs |> Roster.new() |> Roster.consumer_ids()
    last = rank_end(today)

    wh_by_plug =
      last
      |> Date.add(1 - @rank_days)
      |> daily_totals(last, ids)
      |> Enum.group_by(& &1.plug_id, &(&1.energy_wh || 0.0))
      |> Map.new(fn {plug_id, whs} -> {plug_id, Enum.sum(whs)} end)

    ids
    |> Enum.with_index()
    |> Enum.sort_by(fn {id, index} ->
      case wh_by_plug do
        %{^id => wh} -> {0, -wh, index}
        %{} -> {1, 0, index}
      end
    end)
    |> Enum.map(&elem(&1, 0))
  end

  defp rank_end(today) do
    yesterday = Date.add(today, -1)

    case daily_total_range() do
      %Date.Range{last: last} -> Enum.min([last, yesterday], Date)
      nil -> yesterday
    end
  end

  defp where_plugs(query, nil), do: query
  defp where_plugs(query, plug_ids), do: where(query, [d], d.plug_id in ^plug_ids)

  @spec daily_total_range() :: Date.Range.t() | nil
  def daily_total_range do
    case Repo.one(from d in DailyTotal, select: {min(d.date), max(d.date)}) do
      {%Date{} = first, %Date{} = last} -> Date.range(first, last)
      _ -> nil
    end
  end

  @spec dates_with_daily_totals() :: [Date.t()]
  def dates_with_daily_totals,
    do: Repo.all(from d in DailyTotal, distinct: true, select: d.date, order_by: d.date)

  @spec aggregate(String.t(), list, keyword) :: :ok
  def aggregate(timezone, plugs, opts \\ []) do
    today = Keyword.get_lazy(opts, :today, fn -> Ziwoas.Clock.today(timezone) end)
    :ok = Aggregator.run(timezone, plugs, Keyword.put(opts, :today, today))
    broadcast(:aggregated, today)
    :ok
  end

  @spec backup!(String.t(), Date.t(), pos_integer) :: String.t()
  defdelegate backup!(dir, today, keep \\ 7), to: Aggregator
end
