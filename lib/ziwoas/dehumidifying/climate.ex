defmodule Ziwoas.Dehumidifying.Climate do
  @moduledoc """
  What the Entfeuchtung reads: the room's air, the balcony's temperature and the Wandfeuchte
  that follows from both. The wall's inner surface is estimated between outdoor and room
  temperature by the wall factor; the Wandfeuchte is the humidity the room air's vapour has at
  that temperature (ADR-0016). A value without a fresh reading is nil.
  """
  alias Ziwoas.Sensors

  defstruct [:room_c, :room_pct, :outdoor_c, :wall_c, :wall_pct]

  @type t :: %__MODULE__{
          room_c: number | nil,
          room_pct: number | nil,
          outdoor_c: number | nil,
          wall_c: float | nil,
          wall_pct: float | nil
        }

  @spec new(number | nil, number | nil, number | nil, float) :: t
  def new(room_c, room_pct, outdoor_c, wall_factor) do
    wall_c = wall_c(room_c, outdoor_c, wall_factor)

    %__MODULE__{
      room_c: room_c,
      room_pct: room_pct,
      outdoor_c: outdoor_c,
      wall_c: wall_c,
      wall_pct: wall_pct(room_c, room_pct, wall_c)
    }
  end

  defp wall_pct(room_c, room_pct, wall_c) when is_number(room_pct) and is_number(wall_c),
    do: room_pct * Sensors.saturation_hpa(room_c) / Sensors.saturation_hpa(wall_c)

  defp wall_pct(_room_c, _room_pct, _wall_c), do: nil

  defp wall_c(room_c, outdoor_c, factor) when is_number(room_c) and is_number(outdoor_c),
    do: outdoor_c + factor * (room_c - outdoor_c)

  defp wall_c(_room_c, _outdoor_c, _factor), do: nil
end
