defmodule Ziwoas.Dehumidifying.DecisionTest do
  use ExUnit.Case, async: true

  alias Ziwoas.Dehumidifying.{Climate, Decision, Dehumidifier}

  @now ~U[2026-12-02 15:00:00.000000Z]
  @settings %Dehumidifier{on_wall_pct: 75, off_wall_pct: 70, min_room_pct: 40}

  defp decide(overrides) do
    situation =
      Map.merge(
        %{
          climate: %Climate{wall_pct: 72.0, room_pct: 48.0},
          running: false,
          quiet_until: nil,
          press: nil,
          now: @now
        },
        Map.new(overrides)
      )

    Decision.decide(@settings, situation)
  end

  defp wall(wall_pct, room_pct \\ 48.0), do: %Climate{wall_pct: wall_pct, room_pct: room_pct}

  test "it runs from the on threshold" do
    assert %Decision{state: :on, cause: :wall} = decide(climate: wall(75.0))
  end

  test "it stops at the off threshold" do
    assert %Decision{state: :off, cause: :dry_wall} = decide(climate: wall(70.0), running: true)
  end

  test "between the thresholds it keeps its state" do
    assert %Decision{state: :on, cause: :hold} = decide(running: true)
    assert %Decision{state: :off, cause: :hold} = decide(running: false)
  end

  test "below the room's lowest humidity it stays off, whatever the wall says" do
    assert %Decision{state: :off, cause: :dry_room} = decide(climate: wall(90.0, 39.0))
  end

  test "stopped by dry room air, it starts again only two points above" do
    assert %Decision{state: :on, cause: :wall} = decide(climate: wall(90.0, 40.0), running: true)
    assert %Decision{state: :off, cause: :dry_room} = decide(climate: wall(90.0, 41.9))
    assert %Decision{state: :on, cause: :wall} = decide(climate: wall(90.0, 42.0))
  end

  test "without a Wandfeuchte it stays off" do
    assert %Decision{state: :off, cause: :no_reading} =
             decide(climate: %Climate{room_pct: 48.0}, running: true)
  end

  test "a Ruhezeit switches it off until its end" do
    until = ~U[2026-12-03 07:00:00.000000Z]

    assert %Decision{state: :off, cause: :quiet, until: ^until} =
             decide(climate: wall(90.0), running: true, quiet_until: until)
  end

  test "a press holds for four hours, also through a Ruhezeit and against the wall" do
    pressed = ~U[2026-12-02 12:00:00.000000Z]
    until = ~U[2026-12-02 16:00:00.000000Z]

    assert %Decision{state: :on, cause: :manual, until: ^until} =
             decide(press: {:on, pressed}, quiet_until: ~U[2026-12-03 07:00:00.000000Z])

    assert %Decision{state: :off, cause: :manual, until: ^until} =
             decide(press: {:off, pressed}, climate: wall(90.0))
  end

  test "four hours after a press the automation decides again" do
    assert %Decision{state: :on, cause: :wall} =
             decide(press: {:off, ~U[2026-12-02 11:00:00.000000Z]}, climate: wall(90.0))
  end
end
