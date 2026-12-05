defmodule Ziwoas.DehumidifyingTest do
  use Ziwoas.DataCase

  alias Ziwoas.{Dehumidifying, Rooms}
  alias Ziwoas.Dehumidifying.{Dehumidifier, QuietWindow}

  defp config, do: Ziwoas.Config.get()

  defp errors_on(changeset),
    do: Ecto.Changeset.traverse_errors(changeset, fn {message, _opts} -> message end)

  defp place!(room_name) do
    {:ok, room} = Rooms.create(%{name: room_name})
    {:ok, _placed} = Rooms.place_plug("fridge", room.id)
  end

  describe "set_enabled/3" do
    test "a plug without a room cannot be switched on" do
      assert Dehumidifying.set_enabled(config(), Dehumidifying.get("fridge"), true) ==
               {:error, :no_room}
    end

    test "nor one in a room no sensor measures" do
      place!("Keller")

      assert Dehumidifying.set_enabled(config(), Dehumidifying.get("fridge"), true) ==
               {:error, :no_room_sensor}
    end

    test "nor without a balcony sensor" do
      place!("Wohnzimmer")

      indoor_only = %{
        config()
        | sensors: Enum.reject(config().sensors, &(&1.type == :outdoor_meter))
      }

      assert Dehumidifying.set_enabled(indoor_only, Dehumidifying.get("fridge"), true) ==
               {:error, :no_outdoor_sensor}
    end

    test "the first time it brings the nightly Ruhezeit, later it leaves the windows alone" do
      place!("Wohnzimmer")

      assert {:ok, %Dehumidifier{enabled: true} = on} =
               Dehumidifying.set_enabled(config(), Dehumidifying.get("fridge"), true)

      assert [
               %QuietWindow{on_minute: 1260, off_minute: 480, days: [1, 2, 3, 4, 5, 6, 7]} =
                 window
             ] =
               Dehumidifying.quiet_windows("fridge")

      Dehumidifying.delete_quiet_window(window)
      {:ok, off} = Dehumidifying.set_enabled(config(), on, false)
      {:ok, _on} = Dehumidifying.set_enabled(config(), off, true)

      assert Dehumidifying.quiet_windows("fridge") == []
      assert Dehumidifying.enabled_plug_ids() == ["fridge"]
    end
  end

  describe "save/2" do
    test "brings no Ruhezeit; that comes with switching on, also after a save" do
      place!("Wohnzimmer")
      {:ok, _saved} = Dehumidifying.save(Dehumidifying.get("fridge"), %{"on_wall_pct" => "80"})

      assert Dehumidifying.quiet_windows("fridge") == []

      {:ok, _on} = Dehumidifying.set_enabled(config(), Dehumidifying.get("fridge"), true)

      assert [%QuietWindow{on_minute: 1260}] = Dehumidifying.quiet_windows("fridge")
    end

    test "a page that still holds the plug without a row changes the stored one" do
      place!("Wohnzimmer")
      unsaved = Dehumidifying.get("fridge")
      {:ok, _on} = Dehumidifying.set_enabled(config(), unsaved, true)

      assert {:ok, %Dehumidifier{enabled: true, on_wall_pct: 80}} =
               Dehumidifying.save(unsaved, %{"on_wall_pct" => "80"})

      assert {:ok, %Dehumidifier{enabled: true}} =
               Dehumidifying.set_enabled(config(), unsaved, true)

      assert [_nightly] = Dehumidifying.quiet_windows("fridge")
    end

    test "stores thresholds and a wall factor typed with a comma" do
      assert {:ok, saved} =
               Dehumidifying.save(Dehumidifying.get("fridge"), %{
                 "on_wall_pct" => "80",
                 "off_wall_pct" => "72",
                 "min_room_pct" => "42",
                 "wall_factor" => "0,55"
               })

      assert %{on_wall_pct: 80, off_wall_pct: 72, min_room_pct: 42, wall_factor: 0.55} = saved
      assert Dehumidifying.get("fridge").id == saved.id
    end

    test "refuses an off threshold that is not below the on threshold" do
      assert {:error, changeset} =
               Dehumidifying.save(Dehumidifying.get("fridge"), %{
                 "on_wall_pct" => "70",
                 "off_wall_pct" => "70"
               })

      assert %{off_wall_pct: ["Muss unter der Einschaltschwelle liegen"]} = errors_on(changeset)
    end

    test "refuses values out of range and what is no number" do
      assert {:error, changeset} =
               Dehumidifying.save(Dehumidifying.get("fridge"), %{
                 "on_wall_pct" => "120",
                 "min_room_pct" => "viel",
                 "wall_factor" => "1,5"
               })

      assert %{
               on_wall_pct: ["Zwischen 50 und 95 % wählen"],
               min_room_pct: ["Zahl angeben"],
               wall_factor: ["Zwischen 0,3 und 0,9 wählen"]
             } = errors_on(changeset)
    end
  end

  describe "quiet windows" do
    test "are saved, paused and found by the plug they belong to" do
      assert {:ok, window} =
               Dehumidifying.save_quiet_window("fridge", %{
                 "on_at_time" => "22:00",
                 "off_at_time" => "09:00",
                 "days" => ["6", "7"]
               })

      assert %QuietWindow{on_minute: 1320, off_minute: 540, days: [6, 7], enabled: true} = window
      assert Dehumidifying.quiet_window("fridge", to_string(window.id)).id == window.id
      assert Dehumidifying.quiet_window("bkw", to_string(window.id)) == nil

      assert %QuietWindow{enabled: false} = Dehumidifying.set_quiet_window_enabled(window, false)
    end

    test "refuse a window without weekdays" do
      assert {:error, _changeset} =
               Dehumidifying.save_quiet_window("fridge", %{
                 "on_at_time" => "22:00",
                 "off_at_time" => "09:00"
               })
    end
  end
end
