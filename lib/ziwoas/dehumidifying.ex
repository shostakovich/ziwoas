defmodule Ziwoas.Dehumidifying do
  @moduledoc """
  The Entfeuchtung: a dehumidifier on a switchable plug, run by the Wandfeuchte of the room
  the plug stands in (ADR-0016). Settings and Ruhezeiten are rows per plug id; a plug without a
  row has the defaults and is off.
  """
  import Ecto.Query

  alias Ecto.Changeset
  alias Ziwoas.{Clock, Config, Repo, Rooms, Sensors}
  alias Ziwoas.Dehumidifying.{Climate, Decision, Dehumidifier, QuietWindow}
  alias Ziwoas.Plugs.Plug
  alias Ziwoas.Sensors.RoomReading
  alias Ziwoas.Switching.Row
  alias Ziwoas.Switching.Rule
  alias Ziwoas.Switching.Window, as: WindowForm

  @default_quiet %{on_minute: 21 * 60, off_minute: 8 * 60, days: Enum.to_list(1..7)}

  @type unready :: :no_room | :no_room_sensor | :no_outdoor_sensor

  @spec get(String.t()) :: Dehumidifier.t()
  def get(plug_id),
    do: Repo.get_by(Dehumidifier, plug_id: plug_id) || %Dehumidifier{plug_id: plug_id}

  @doc "The plug ids whose Entfeuchtung is switched on."
  @spec enabled_plug_ids() :: [String.t()]
  def enabled_plug_ids,
    do: Repo.all(from d in Dehumidifier, where: d.enabled, select: d.plug_id)

  @spec change(Dehumidifier.t(), map) :: Changeset.t()
  def change(dehumidifier, params \\ %{}), do: Dehumidifier.changeset(dehumidifier, params)

  @spec save(Dehumidifier.t(), map) :: {:ok, Dehumidifier.t()} | {:error, Changeset.t()}
  def save(dehumidifier, params), do: dehumidifier |> change(params) |> store()

  @doc """
  Switches the plug's Entfeuchtung on or off. On needs a room whose sensors measure temperature
  and humidity, and a balcony sensor; the first time it also gets the nightly Ruhezeit.
  """
  @spec set_enabled(Config.t(), Dehumidifier.t(), boolean) ::
          {:ok, Dehumidifier.t()} | {:error, unready}
  def set_enabled(_config, dehumidifier, false),
    do: dehumidifier |> Changeset.change(enabled: false) |> store()

  def set_enabled(config, dehumidifier, true) do
    with :ok <- ready(config, dehumidifier.plug_id) do
      Repo.transaction(fn ->
        stored = get(dehumidifier.plug_id)
        if is_nil(stored.enabled_at), do: Repo.insert!(default_quiet(stored.plug_id))

        stored
        |> Changeset.change(enabled: true, enabled_at: Clock.now())
        |> Repo.insert_or_update!()
      end)
    end
  end

  defp default_quiet(plug_id),
    do: struct!(QuietWindow, Map.put(@default_quiet, :plug_id, plug_id))

  # The row as stored now takes the changes: a page may still hold the plug without one.
  defp store(%Changeset{data: %Dehumidifier{id: nil, plug_id: plug_id}} = changeset),
    do: %{changeset | data: get(plug_id)} |> Repo.insert_or_update()

  defp store(changeset), do: Repo.update(changeset)

  defp ready(config, plug_id) do
    cond do
      is_nil(room_name(plug_id)) -> {:error, :no_room}
      not measures_air?(config, room_name(plug_id)) -> {:error, :no_room_sensor}
      not Enum.any?(config.sensors, &(&1.type == :outdoor_meter)) -> {:error, :no_outdoor_sensor}
      true -> :ok
    end
  end

  defp measures_air?(config, room) do
    quantities = Sensors.room_quantities(config, room)
    :temperature in quantities and :humidity in quantities
  end

  defp room_name(plug_id) do
    case Rooms.get(Rooms.plug_room(plug_id)) do
      nil -> nil
      room -> room.name
    end
  end

  @doc "The room's air and the balcony's temperature now, with the Wandfeuchte they give."
  @spec climate(Config.t(), Dehumidifier.t(), DateTime.t()) :: Climate.t()
  def climate(config, dehumidifier, now) do
    room = room_name(dehumidifier.plug_id)
    values = room_values(room && Sensors.room_reading(config, room, now))
    outdoor = Sensors.fresh_outdoor(config, now)

    Climate.new(
      number(values[:temperature]),
      number(values[:humidity]),
      outdoor && outdoor.temperature,
      dehumidifier.wall_factor
    )
  end

  defp room_values(%RoomReading{values: values}), do: values
  defp room_values(nil), do: %{}

  defp number(%{value: value}), do: value
  defp number(nil), do: nil

  @doc "What the plug's dehumidifier should do now, given the plug's row and the climate."
  @spec decide(Dehumidifier.t(), Row.t(), Climate.t(), String.t()) :: Decision.t()
  def decide(dehumidifier, %Row{now: now} = row, climate, zone) do
    Decision.decide(dehumidifier, %{
      climate: climate,
      running: Row.on?(row),
      quiet_until: QuietWindow.quiet_until(quiet_windows(dehumidifier.plug_id), now, zone),
      press: press_since(Row.press(row), dehumidifier.enabled_at),
      now: now
    })
  end

  # A switch from before the Entfeuchtung was switched on is not a press against it.
  defp press_since({_state, at} = press, %DateTime{} = enabled_at) do
    if DateTime.compare(at, enabled_at) == :lt, do: nil, else: press
  end

  defp press_since(press, _enabled_at), do: press

  @doc "Whether `plug` may carry an Entfeuchtung at all."
  @spec eligible?(Plug.t()) :: boolean
  def eligible?(%Plug{switchable: switchable, driver: driver}),
    do: switchable and driver == :shelly

  @spec quiet_windows(String.t()) :: [QuietWindow.t()]
  def quiet_windows(plug_id),
    do:
      Repo.all(from w in QuietWindow, where: w.plug_id == ^plug_id, order_by: [w.on_minute, w.id])

  @spec quiet_window(String.t(), term) :: QuietWindow.t() | nil
  def quiet_window(plug_id, id) when is_binary(id) do
    case Integer.parse(id) do
      {id, ""} -> Repo.one(from w in QuietWindow, where: w.plug_id == ^plug_id and w.id == ^id)
      _ -> nil
    end
  end

  def quiet_window(_plug_id, _id), do: nil

  @doc "The plugs' window form, so both share fields, validation and messages."
  @spec change_quiet_window(QuietWindow.t() | nil, map) :: Changeset.t()
  def change_quiet_window(window \\ nil, attrs \\ %{}),
    do: WindowForm.changeset(form(window), attrs)

  defp form(nil), do: %WindowForm{}

  defp form(%QuietWindow{} = window),
    do: WindowForm.new(to_string(window.id), window.on_minute, window.off_minute, window.days)

  @spec save_quiet_window(String.t(), map, QuietWindow.t() | nil) ::
          {:ok, QuietWindow.t()} | {:error, Changeset.t()}
  def save_quiet_window(plug_id, attrs, window \\ nil) do
    with {:ok, form} <- window |> change_quiet_window(attrs) |> Changeset.apply_action(:insert) do
      (window || %QuietWindow{plug_id: plug_id})
      |> Changeset.change(
        on_minute: Rule.minutes_from(form.on_at_time),
        off_minute: Rule.minutes_from(form.off_at_time),
        days: form.days
      )
      |> Repo.insert_or_update()
    end
  end

  @spec set_quiet_window_enabled(QuietWindow.t(), boolean) :: QuietWindow.t()
  def set_quiet_window_enabled(window, enabled) when is_boolean(enabled),
    do: window |> Changeset.change(enabled: enabled) |> Repo.update!()

  @spec delete_quiet_window(QuietWindow.t()) :: :ok
  def delete_quiet_window(window) do
    Repo.delete!(window)
    :ok
  end
end
