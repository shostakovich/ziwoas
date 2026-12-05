defmodule Ziwoas.Dehumidifying.QuietWindow do
  @moduledoc "A weekly Ruhezeit of a plug's Entfeuchtung; `days` are the ISO weekdays it starts on."
  use Ziwoas.Schema

  alias Ziwoas.LocalDay
  alias Ziwoas.Switching.{Rule, Schedule}

  @type t :: %__MODULE__{}

  schema "dehumidifier_quiet_windows" do
    field :plug_id, :string
    field :on_minute, :integer
    field :off_minute, :integer
    field :days, {:array, :integer}, default: []
    field :enabled, :boolean, default: true
    timestamps()
  end

  @doc "As the plugs' schedule entry, so the plugs' list renders it."
  @spec entry(t) :: Schedule.Window.t()
  def entry(%__MODULE__{} = window) do
    half =
      &%Rule{
        id: window.id,
        group_id: to_string(window.id),
        action: &1,
        at_minute: &2,
        days: window.days,
        enabled: window.enabled
      }

    %Schedule.Window{on: half.(:on, window.on_minute), off: half.(:off, window.off_minute)}
  end

  @doc "When the Ruhezeit running at `now` ends; nil outside every enabled window."
  @spec quiet_until([t], DateTime.t(), String.t()) :: DateTime.t() | nil
  def quiet_until(windows, now, zone) do
    today = LocalDay.date(now, zone)

    ends =
      for window <- windows,
          window.enabled,
          date <- [Date.add(today, -1), today],
          Date.day_of_week(date) in window.days,
          start = local(date, window.on_minute, zone),
          stop = local(stop_date(window, date), window.off_minute, zone),
          DateTime.compare(start, now) != :gt and DateTime.compare(now, stop) == :lt,
          do: stop

    case ends do
      [] -> nil
      ends -> ends |> Enum.max(DateTime) |> DateTime.shift_zone!("Etc/UTC")
    end
  end

  defp stop_date(%__MODULE__{off_minute: off, on_minute: on}, date) when off > on, do: date
  defp stop_date(_overnight, date), do: Date.add(date, 1)

  defp local(date, minute, zone),
    do:
      date
      |> NaiveDateTime.new!(Time.new!(div(minute, 60), rem(minute, 60), 0))
      |> LocalDay.to_instant(zone)
end
