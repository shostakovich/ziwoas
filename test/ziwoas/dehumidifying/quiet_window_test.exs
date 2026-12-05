defmodule Ziwoas.Dehumidifying.QuietWindowTest do
  use ExUnit.Case, async: true

  alias Ziwoas.Dehumidifying.QuietWindow

  @zone "Europe/Berlin"
  @weeknights %QuietWindow{on_minute: 21 * 60, off_minute: 7 * 60, days: [1, 2, 3, 4, 5]}

  # 2026-12-02 is a Wednesday.
  defp at(date, time), do: DateTime.new!(date, time, @zone)

  test "outside every window nothing is quiet" do
    assert QuietWindow.quiet_until([@weeknights], at(~D[2026-12-02], ~T[20:59:00]), @zone) == nil
    assert QuietWindow.quiet_until([], at(~D[2026-12-02], ~T[23:00:00]), @zone) == nil
  end

  test "a window is quiet from its start to its end on the next morning" do
    assert QuietWindow.quiet_until([@weeknights], at(~D[2026-12-02], ~T[21:00:00]), @zone) ==
             ~U[2026-12-03 06:00:00Z]

    assert QuietWindow.quiet_until([@weeknights], at(~D[2026-12-03], ~T[06:59:00]), @zone) ==
             ~U[2026-12-03 06:00:00Z]

    assert QuietWindow.quiet_until([@weeknights], at(~D[2026-12-03], ~T[07:00:00]), @zone) == nil
  end

  test "the weekday is the one the window starts on" do
    assert QuietWindow.quiet_until([@weeknights], at(~D[2026-12-05], ~T[06:00:00]), @zone)
    assert QuietWindow.quiet_until([@weeknights], at(~D[2026-12-05], ~T[22:00:00]), @zone) == nil
    assert QuietWindow.quiet_until([@weeknights], at(~D[2026-12-06], ~T[06:00:00]), @zone) == nil
  end

  test "a window within one day ends on that day" do
    nap = %QuietWindow{on_minute: 13 * 60, off_minute: 15 * 60, days: [3]}

    assert QuietWindow.quiet_until([nap], at(~D[2026-12-02], ~T[12:59:00]), @zone) == nil

    assert QuietWindow.quiet_until([nap], at(~D[2026-12-02], ~T[14:00:00]), @zone) ==
             ~U[2026-12-02 14:00:00Z]

    assert QuietWindow.quiet_until([nap], at(~D[2026-12-02], ~T[15:00:00]), @zone) == nil
    assert QuietWindow.quiet_until([nap], at(~D[2026-12-03], ~T[14:00:00]), @zone) == nil
  end

  test "a paused window is not quiet" do
    paused = %{@weeknights | enabled: false}
    assert QuietWindow.quiet_until([paused], at(~D[2026-12-02], ~T[23:00:00]), @zone) == nil
  end

  test "of overlapping windows the later end counts" do
    late = %QuietWindow{on_minute: 22 * 60, off_minute: 9 * 60, days: [3]}

    assert QuietWindow.quiet_until([@weeknights, late], at(~D[2026-12-02], ~T[23:00:00]), @zone) ==
             ~U[2026-12-03 08:00:00Z]
  end
end
