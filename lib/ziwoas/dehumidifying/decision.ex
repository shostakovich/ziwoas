defmodule Ziwoas.Dehumidifying.Decision do
  @moduledoc """
  Whether a dehumidifier should run now. A press holds for four hours, also through a Ruhezeit;
  a Ruhezeit switches off; without a fresh Wandfeuchte or below the room's lowest humidity it
  stays off, and starts again only two points above that; else it runs from the on threshold
  down to the off threshold and keeps its state in between.
  """
  alias Ziwoas.Dehumidifying.{Climate, Dehumidifier}

  @enforce_keys [:state, :cause]
  defstruct [:state, :cause, :until]

  @type state :: :on | :off
  @type cause :: :manual | :quiet | :no_reading | :dry_room | :wall | :dry_wall | :hold
  @type t :: %__MODULE__{state: state, cause: cause, until: DateTime.t() | nil}
  @type press :: {state, DateTime.t()}

  @typedoc "`running` is the plug's state now, `quiet_until` the end of the Ruhezeit it is in."
  @type situation :: %{
          climate: Climate.t(),
          running: boolean,
          quiet_until: DateTime.t() | nil,
          press: press | nil,
          now: DateTime.t()
        }

  @manual_s 4 * 3600
  @dry_room_release_pct 2

  @spec decide(Dehumidifier.t(), situation) :: t
  def decide(%Dehumidifier{} = settings, situation) do
    with nil <- manual(situation.press, situation.now),
         nil <- quiet(situation.quiet_until),
         do: by_climate(settings, situation.climate, situation.running)
  end

  defp manual({state, at}, now) do
    until = DateTime.add(at, @manual_s)

    if DateTime.compare(now, until) == :lt,
      do: %__MODULE__{state: state, cause: :manual, until: until}
  end

  defp manual(nil, _now), do: nil

  defp quiet(nil), do: nil
  defp quiet(until), do: %__MODULE__{state: :off, cause: :quiet, until: until}

  defp by_climate(settings, %Climate{wall_pct: wall_pct, room_pct: room_pct}, running)
       when is_number(wall_pct) and is_number(room_pct) do
    cond do
      dry_room?(room_pct, settings.min_room_pct, running) ->
        %__MODULE__{state: :off, cause: :dry_room}

      wall_pct >= settings.on_wall_pct ->
        %__MODULE__{state: :on, cause: :wall}

      wall_pct <= settings.off_wall_pct ->
        %__MODULE__{state: :off, cause: :dry_wall}

      true ->
        %__MODULE__{state: if(running, do: :on, else: :off), cause: :hold}
    end
  end

  defp by_climate(_settings, _climate, _running),
    do: %__MODULE__{state: :off, cause: :no_reading}

  defp dry_room?(room_pct, min_room_pct, true), do: room_pct < min_room_pct

  defp dry_room?(room_pct, min_room_pct, false),
    do: room_pct < min_room_pct + @dry_room_release_pct
end
