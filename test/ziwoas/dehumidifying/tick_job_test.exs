defmodule Ziwoas.Dehumidifying.TickJobTest do
  use Ziwoas.DataCase

  import Ecto.Query

  alias Ziwoas.{Clock, Dehumidifying, FakeShelly, Repo, Rooms, Sensors, TestClock}
  alias Ziwoas.Dehumidifying.TickJob
  alias Ziwoas.Plugs.State
  alias Ziwoas.Switching.Command

  @morning "2026-12-02T08:00:00+01:00"
  @afternoon "2026-12-02T16:00:00+01:00"
  @night "2026-12-02T22:00:00+01:00"

  setup do
    TestClock.freeze(@morning)
    config = Ziwoas.Config.get()
    {:ok, room} = Rooms.create(%{name: "Wohnzimmer"})
    {:ok, _placed} = Rooms.place_plug("fridge", room.id)
    {:ok, _on} = Dehumidifying.set_enabled(config, Dehumidifying.get("fridge"), true)
    TestClock.freeze(@afternoon)
    FakeShelly.serve("fridge")

    %{config: config}
  end

  defp air!(room_pct, outdoor_c \\ 0.0) do
    {:ok, _} =
      Sensors.create_reading("TEST_INDOOR", Clock.now(), %{temperature: 20.5, humidity: room_pct})

    {:ok, _} =
      Sensors.create_reading("TEST_OUTDOOR", Clock.now(), %{
        temperature: outdoor_c,
        humidity: 80.0
      })
  end

  defp plug!(output, since \\ "2026-12-01T08:00:00+01:00") do
    at = Clock.parse!(since)
    Repo.insert!(%State{plug_id: "fridge", output: output, inserted_at: at, updated_at: at})
    insert_sample!("fridge", DateTime.to_unix(Clock.now()), 0.0, 1)
  end

  defp command!(action, source, at) do
    at = Clock.parse!(at)

    Repo.insert!(%Command{
      plug_id: "fridge",
      action: action,
      source: source,
      inserted_at: at,
      updated_at: at
    })
  end

  defp tick(config), do: TickJob.perform(config: config)

  test "a wet wall switches the dehumidifier on, as the automation", %{config: config} do
    air!(55.0)
    plug!(false)
    command!(:off, :automation, "2026-12-01T09:00:00+01:00")

    assert [{"fridge", %{state: :on, cause: :wall}}] = tick(config)

    assert_received {:shelly_rpc, "fridge", "Switch.Set", %{on: true}}

    assert %Command{action: :on, source: :automation} =
             Repo.one(from c in Command, order_by: [desc: c.id], limit: 1)
  end

  test "a dry wall switches a running dehumidifier off", %{config: config} do
    air!(41.0)
    plug!(true)
    command!(:on, :automation, "2026-12-01T09:00:00+01:00")

    assert [{"fridge", %{state: :off, cause: :dry_wall}}] = tick(config)
    assert_received {:shelly_rpc, "fridge", "Switch.Set", %{on: false}}
  end

  test "mild weather leaves the same room air alone", %{config: config} do
    air!(55.0, 16.0)
    plug!(false)
    command!(:off, :automation, "2026-12-01T09:00:00+01:00")

    assert [{"fridge", %{state: :off, cause: :dry_wall}}] = tick(config)
    refute_received {:shelly_rpc, _id, _method, _params}
  end

  test "the Ruhezeit switches it off and keeps it off", %{config: config} do
    TestClock.freeze(@night)
    air!(60.0)
    plug!(true)
    command!(:on, :automation, "2026-12-02T18:00:00+01:00")

    assert [{"fridge", %{state: :off, cause: :quiet}}] = tick(config)
    assert_received {:shelly_rpc, "fridge", "Switch.Set", %{on: false}}
  end

  test "a press holds for four hours, also in the Ruhezeit", %{config: config} do
    TestClock.freeze(@night)
    air!(60.0)
    plug!(true)
    command!(:on, :manual, "2026-12-02T21:30:00+01:00")

    assert [{"fridge", %{state: :on, cause: :manual}}] = tick(config)
    refute_received {:shelly_rpc, _id, _method, _params}
  end

  test "switching on the device itself is a press too", %{config: config} do
    air!(41.0)
    command!(:off, :automation, "2026-12-02T12:00:00+01:00")
    plug!(true, "2026-12-02T15:00:00+01:00")

    assert [{"fridge", %{state: :on, cause: :manual}}] = tick(config)
    refute_received {:shelly_rpc, _id, _method, _params}
  end

  test "a switch from before the Entfeuchtung was switched on is no press", %{config: config} do
    air!(55.0)
    plug!(false)
    command!(:off, :manual, "2026-12-02T07:00:00+01:00")

    assert [{"fridge", %{state: :on, cause: :wall}}] = tick(config)
    assert_received {:shelly_rpc, "fridge", "Switch.Set", %{on: true}}
  end

  test "without a fresh reading a running dehumidifier is switched off", %{config: config} do
    plug!(true)
    command!(:on, :automation, "2026-12-01T09:00:00+01:00")

    assert [{"fridge", %{state: :off, cause: :no_reading}}] = tick(config)
    assert_received {:shelly_rpc, "fridge", "Switch.Set", %{on: false}}
  end

  test "a reading that has grown old counts as none", %{config: config} do
    air!(55.0)
    plug!(true)
    command!(:on, :automation, "2026-12-01T09:00:00+01:00")
    TestClock.freeze("2026-12-02T16:31:00+01:00")
    insert_sample!("fridge", DateTime.to_unix(Clock.now()), 0.0, 1)

    assert [{"fridge", %{state: :off, cause: :no_reading}}] = tick(config)
  end

  test "a plug that is no switchable Shelly is passed over", %{config: config} do
    air!(55.0)
    plug!(false)
    plugs = Enum.map(config.plugs, &%{&1 | switchable: false})

    assert tick(%{config | plugs: plugs}) == []
    refute_received {:shelly_rpc, _id, _method, _params}
  end

  test "an offline plug is left alone", %{config: config} do
    air!(55.0)

    assert [{"fridge", %{state: :on}}] = tick(config)
    refute_received {:shelly_rpc, _id, _method, _params}
  end

  test "a switched-off Entfeuchtung does nothing", %{config: config} do
    {:ok, _off} = Dehumidifying.set_enabled(config, Dehumidifying.get("fridge"), false)
    air!(55.0)
    plug!(false)

    assert tick(config) == []
    refute_received {:shelly_rpc, _id, _method, _params}
  end
end
