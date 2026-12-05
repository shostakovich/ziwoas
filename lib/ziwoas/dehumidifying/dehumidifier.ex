defmodule Ziwoas.Dehumidifying.Dehumidifier do
  @moduledoc """
  A plug's Entfeuchtung settings: whether it runs, the Wandfeuchte it switches on and off at,
  the room humidity it never dries below and the wall factor (ADR-0016).
  """
  use Ziwoas.Schema

  import Ecto.Changeset

  alias Ziwoas.Economics.DecimalInput

  @type t :: %__MODULE__{}

  @on_wall_pct 50..95
  @off_wall_pct 40..90
  @min_room_pct 30..60
  @min_wall_factor 0.3
  @max_wall_factor 0.9

  schema "dehumidifiers" do
    field :plug_id, :string
    field :enabled, :boolean, default: false
    field :enabled_at, :utc_datetime_usec
    field :on_wall_pct, :integer, default: 75
    field :off_wall_pct, :integer, default: 70
    field :min_room_pct, :integer, default: 40
    field :wall_factor, :float, default: 0.6
    timestamps()
  end

  @spec changeset(t, map) :: Ecto.Changeset.t()
  def changeset(dehumidifier, params) do
    dehumidifier
    |> cast(
      DecimalInput.normalize(params, "wall_factor"),
      [:on_wall_pct, :off_wall_pct, :min_room_pct, :wall_factor],
      message: fn _field, _meta -> "Zahl angeben" end
    )
    |> validate_required([:on_wall_pct, :off_wall_pct, :min_room_pct, :wall_factor],
      message: "Zahl angeben"
    )
    |> validate_within(:on_wall_pct, @on_wall_pct)
    |> validate_within(:off_wall_pct, @off_wall_pct)
    |> validate_within(:min_room_pct, @min_room_pct)
    |> validate_number(:wall_factor,
      greater_than_or_equal_to: @min_wall_factor,
      less_than_or_equal_to: @max_wall_factor,
      message: "Zwischen 0,3 und 0,9 wählen"
    )
    |> validate_off_below_on()
  end

  defp validate_within(changeset, field, first..last//_),
    do:
      validate_number(changeset, field,
        greater_than_or_equal_to: first,
        less_than_or_equal_to: last,
        message: "Zwischen #{first} und #{last} % wählen"
      )

  defp validate_off_below_on(changeset) do
    on = get_field(changeset, :on_wall_pct)
    off = get_field(changeset, :off_wall_pct)

    if is_integer(on) and is_integer(off) and off >= on,
      do: add_error(changeset, :off_wall_pct, "Muss unter der Einschaltschwelle liegen"),
      else: changeset
  end
end
