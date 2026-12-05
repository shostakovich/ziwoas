defmodule ZiwoasWeb.DeviceLiveTest do
  use ZiwoasWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Ziwoas.{Clock, Repo, Rooms, TestClock}
  alias Ziwoas.Lights.Light
  alias Ziwoas.Switching
  alias Ziwoas.Switching.Command

  @now "2026-06-15T17:00:00+02:00"

  setup do
    TestClock.freeze(@now)
    :ok
  end

  defp page(conn),
    do: conn |> get(~p"/switches/plugs/fridge") |> html_response(200) |> LazyHTML.from_document()

  defp count(doc, selector), do: doc |> LazyHTML.query(selector) |> Enum.count()

  defp text(doc, selector),
    do: doc |> LazyHTML.query(selector) |> LazyHTML.text() |> plain()

  defp plain(text),
    do: text |> String.replace(["⁠", " "], " ") |> String.split() |> Enum.join(" ")

  defp unix_now, do: Clock.parse!(@now) |> DateTime.to_unix()

  defp open_page(conn) do
    {:ok, view, _html} = live(conn, ~p"/switches/plugs/fridge")
    view
  end

  defp manual_on!(at) do
    Repo.insert!(%Command{
      plug_id: "fridge",
      action: :on,
      source: :manual,
      inserted_at: Clock.parse!(at),
      updated_at: Clock.parse!(at)
    })
  end

  defp options(view),
    do:
      view
      |> render()
      |> LazyHTML.from_document()
      |> LazyHTML.query("#room_form select[name='place[room_id]'] option")
      |> Enum.map(&String.trim(LazyHTML.text(&1)))

  test "crafted presses for another plug do nothing", %{conn: conn} do
    Ziwoas.FakeShelly.serve("fridge")
    view = open_page(conn)

    for params <- [
          %{"plug_id" => "bkw", "state" => "on"},
          %{"plug_id" => "nope", "state" => "on"}
        ] do
      render_hook(view, "switch_plug", params)
    end

    render_async(view)
    refute_received {:shelly_rpc, _id, _method, _params}
  end

  test "a plug's page follows its power reports", %{conn: conn} do
    state = Repo.insert!(%Ziwoas.Plugs.State{plug_id: "fridge", output: false})
    insert_sample!("fridge", unix_now() - 1, 0.0, 1)
    view = open_page(conn)
    assert has_element?(view, "#device_state [data-headline]", "Aus")

    Repo.update!(Ecto.Changeset.change(state, output: true))
    insert_sample!("fridge", unix_now(), 84.0, 2)
    send(view.pid, {:live, %{}})

    assert has_element?(view, "#device_state [data-headline]", ~r/An\W+84 W/u)
  end

  describe "a plug's page" do
    test "shows the plug's schedule and the two editors' buttons", %{conn: conn} do
      Switching.save_window("fridge", %{
        on_at_time: "18:00",
        off_at_time: "23:00",
        days: [1, 2, 3, 4, 5]
      })

      doc = page(conn)

      assert text(doc, "h1") =~ "Kühlschrank"
      assert text(doc, "#device_schedule h2") == "Schaltzeiten"

      assert text(doc, "#device_schedule li[id^=sw_entry_fridge_]") =~ "Mo–Fr · 18:00–23:00"

      assert doc
             |> LazyHTML.query("#device_schedule button[phx-click=new_entry]")
             |> Enum.map(&String.trim(LazyHTML.text(&1))) ==
               ["Zeitfenster", "Einzelschaltung"]
    end

    test "lists a Zeitfenster as one row and each Einzelschaltung as its own", %{conn: conn} do
      assert count(page(conn), "#device_schedule li[id^=sw_entry_fridge_]") == 0

      Switching.save_window("fridge", %{on_at_time: "18:00", off_at_time: "23:00", days: [1]})

      for at <- ["01:00", "02:00"],
          do: Switching.save_single("fridge", %{at_minute_time: at, action: :off, days: [1]})

      assert count(page(conn), "#device_schedule li[id^=sw_entry_fridge_]") == 3
    end

    test "the status line says since when, where from and what comes next", %{conn: conn} do
      insert_sample!("fridge", unix_now() - 10, 5, 1)
      Switching.save_window("fridge", %{on_at_time: "06:00", off_at_time: "18:00", days: [1]})
      manual_on!("2026-06-14T22:00:00+02:00")

      assert text(page(conn), "#device_state [data-status]") ==
               "An seit gestern 22:00 (manuell) · schaltet um 18:00 aus"
    end

    test "an edge that keeps the state gives way to the one that switches", %{conn: conn} do
      insert_sample!("fridge", unix_now() - 10, 5, 1)
      Switching.save_window("fridge", %{on_at_time: "18:00", off_at_time: "22:00", days: [1]})
      manual_on!("2026-06-15T14:00:00+02:00")

      assert text(page(conn), "#device_state [data-status]") ==
               "An seit 14:00 (manuell) · schaltet um 22:00 aus"
    end

    test "a lit plug heads with its watts, a silent one with „Nicht erreichbar“", %{conn: conn} do
      doc = page(conn)
      assert text(doc, "#device_state [data-headline]") == "Nicht erreichbar"
      assert text(doc, "#device_state [data-status]") == "Noch keine Statusmeldung"
      assert text(doc, "header .badge") == "Offline"
      assert count(doc, "#device_state button.sw-knob[disabled]") == 1

      insert_sample!("fridge", unix_now(), 84.4, 1)
      Repo.insert!(%Ziwoas.Plugs.State{plug_id: "fridge", output: true})
      doc = page(conn)

      assert text(doc, "#device_state [data-headline]") == "An · 84 W"
      assert count(doc, "header .badge") == 0

      assert count(
               doc,
               "#device_state button.sw-knob[aria-pressed=true][phx-value-state=off]"
             ) == 1
    end

    test "names the lamps hanging on the plug, each a link", %{conn: conn} do
      assert count(page(conn), "[data-lamps]") == 0

      Repo.insert!(%Light{key: "L1", name: "Stehlampe", sku: "H607C", shelly_plug_id: "fridge"})
      Repo.insert!(%Light{key: "L2", name: "Uplighter", sku: "H60B0", shelly_plug_id: "fridge"})
      Repo.insert!(%Light{key: "L3", name: "Anderswo", sku: "H60B0"})
      doc = page(conn)

      assert text(doc, "#device_state [data-lamps]") ==
               "Hängt an dieser Steckdose: Stehlampe, Uplighter"

      assert doc
             |> LazyHTML.query("#device_state [data-lamps] a")
             |> LazyHTML.attribute("href") == ["/lights/L1", "/lights/L2"]
    end
  end

  describe "the room select" do
    test "without rooms it says where to make one", %{conn: conn} do
      view = open_page(conn)
      assert options(view) == ["Ohne Raum"]
      assert has_element?(view, "#device_room", "Noch keine Räume")
    end

    test "places the plug, and the blank choice takes it out again", %{conn: conn} do
      {:ok, _bath} = Rooms.create(%{"name" => "Bad"})
      {:ok, kitchen} = Rooms.create(%{"name" => "Küche"})
      view = open_page(conn)

      assert options(view) == ["Ohne Raum", "Bad", "Küche"]
      refute has_element?(view, "#room_form option[selected]")

      view |> form("#room_form", place: %{room_id: kitchen.id}) |> render_change()

      assert Rooms.plug_room("fridge") == kitchen.id
      assert has_element?(view, "#flash-info", "Steht jetzt unter Küche.")
      assert has_element?(view, "#room_form option[value='#{kitchen.id}'][selected]")

      {:ok, switches, _html} = live(conn, ~p"/switches")
      assert has_element?(switches, "#room-#{kitchen.id} #sw_card_fridge")

      view |> form("#room_form", place: %{room_id: ""}) |> render_change()

      assert Rooms.plug_room("fridge") == nil
      assert has_element?(view, "#flash-info", "Ohne Raum gespeichert.")
    end

    test "a room deleted meanwhile is refused and the plug stays where it was", %{conn: conn} do
      {:ok, bath} = Rooms.create(%{"name" => "Bad"})
      view = open_page(conn)
      Rooms.delete(bath)

      render_change(view, "place", %{"place" => %{"room_id" => to_string(bath.id)}})

      assert Rooms.plug_room("fridge") == nil
      assert has_element?(view, "#flash-error", "Diesen Raum gibt es nicht mehr.")
      assert options(view) == ["Ohne Raum"]
    end
  end

  describe "an unknown device" do
    test "is a 404 for a plug that is unknown or does not switch, and a heater unknown", %{
      conn: conn
    } do
      for path <- [~p"/switches/plugs/nope", ~p"/switches/plugs/bkw", ~p"/switches/heaters/nope"] do
        assert_error_sent 404, fn -> get(conn, path) end
        assert_raise ZiwoasWeb.DeviceLive.NotFound, fn -> live(conn, path) end
      end
    end
  end

  describe "a plug's Entfeuchtung" do
    alias Ziwoas.{Dehumidifying, Sensors}

    @winter "2026-12-02T16:00:00+01:00"

    defp living_room! do
      {:ok, room} = Rooms.create(%{name: "Wohnzimmer"})
      {:ok, _placed} = Rooms.place_plug("fridge", room.id)
    end

    defp air!(room_pct) do
      {:ok, _} =
        Sensors.create_reading("TEST_INDOOR", Clock.now(), %{
          temperature: 20.5,
          humidity: room_pct
        })

      {:ok, _} =
        Sensors.create_reading("TEST_OUTDOOR", Clock.now(), %{temperature: 0.8, humidity: 80.0})
    end

    defp dehumidifying! do
      living_room!()
      TestClock.freeze("2026-12-02T08:00:00+01:00")

      {:ok, _on} =
        Dehumidifying.set_enabled(Ziwoas.Config.get(), Dehumidifying.get("fridge"), true)

      TestClock.freeze(@winter)
    end

    defp online!, do: insert_sample!("fridge", DateTime.to_unix(Clock.now()), 0.0, 1)

    defp toggle(view, value),
      do:
        view
        |> element("#dehumidifying_enabled_form")
        |> render_change(%{"dehumidifying" => value})

    setup do
      TestClock.freeze(@winter)
      :ok
    end

    test "is off at first and shows neither readings nor thresholds", %{conn: conn} do
      doc = page(conn)

      assert text(doc, "#dehumidifying h2") == "Entfeuchtung"
      assert text(doc, "[data-dehumidifying-status]") =~ "Luftentfeuchter"
      assert count(doc, "#dehumidifier_form") == 0
      assert count(doc, "#dehumidifying_quiet") == 0
    end

    test "a refused switch-on comes back as a fresh, unchecked toggle", %{conn: conn} do
      view = open_page(conn)
      assert has_element?(view, "#dehumidifying_enabled_0:not([checked])")

      toggle(view, "true")

      assert has_element?(view, "#dehumidifying_enabled_1:not([checked])")
      refute has_element?(view, "#dehumidifying_enabled_0")
    end

    test "cannot be switched on while the plug stands in no room", %{conn: conn} do
      view = open_page(conn)

      assert toggle(view, "true") =~ "Stelle die Steckdose erst in einen Raum."
      refute Dehumidifying.get("fridge").enabled
    end

    test "switched on, it shows the wall, its state and the nightly Ruhezeit", %{conn: conn} do
      living_room!()
      air!(47.0)
      online!()
      view = open_page(conn)

      toggle(view, "true")
      doc = view |> render() |> LazyHTML.from_document()

      assert Dehumidifying.get("fridge").enabled
      assert text(doc, "[data-wall-pct]") =~ "Wandfeuchte 78"
      assert text(doc, "[data-wall-c]") =~ "Wand geschätzt 12,6"

      assert text(doc, "[data-dehumidifying-status]") ==
               "Läuft, bis die Wandfeuchte auf 70 % fällt."

      assert text(doc, "#dehumidifying_quiet li[id^=sw_entry_quiet_fridge_]") =~ "21:00–08:00"
    end

    test "says why it pauses", %{conn: conn} do
      dehumidifying!()

      assert text(page(conn), "[data-dehumidifying-status]") ==
               "Pausiert: die Steckdose ist nicht erreichbar."

      online!()

      assert text(page(conn), "[data-dehumidifying-status]") ==
               "Pausiert: kein frischer Messwert aus Raum oder vom Balkon."

      TestClock.freeze("2026-12-02T22:00:00+01:00")
      online!()
      assert text(page(conn), "[data-dehumidifying-status]") == "Ruhezeit bis 08:00."
    end

    test "a press shows until when it holds", %{conn: conn} do
      dehumidifying!()
      air!(47.0)
      online!()
      manual_on!("2026-12-02T15:00:00+01:00")

      assert text(page(conn), "[data-dehumidifying-status]") ==
               "Manuell geschaltet, die Entfeuchtung übernimmt um 19:00 wieder."
    end

    test "saves thresholds and refuses an off threshold above the on threshold", %{conn: conn} do
      dehumidifying!()
      view = open_page(conn)

      html =
        view
        |> form("#dehumidifier_form", dehumidifier: %{on_wall_pct: "70", off_wall_pct: "72"})
        |> render_submit()

      assert html =~ "Muss unter der Einschaltschwelle liegen"
      assert has_element?(view, "#dehumidifier_form_errors")

      view
      |> form("#dehumidifier_form",
        dehumidifier: %{on_wall_pct: "80", off_wall_pct: "72", wall_factor: "0,55"}
      )
      |> render_submit()

      assert %{on_wall_pct: 80, off_wall_pct: 72, wall_factor: 0.55} = Dehumidifying.get("fridge")
      assert render(view) =~ "Schwellen gespeichert."
    end

    test "adds a Ruhezeit beside the plug's own Schaltzeiten", %{conn: conn} do
      dehumidifying!()
      view = open_page(conn)

      view |> element("#sw_new_window_quiet_fridge") |> render_click()
      assert has_element?(view, "#sw_quiet_fridge_new_title", "Neue Ruhezeit")
      refute has_element?(view, "#sw_fridge_new_form")

      view
      |> form("#sw_quiet_fridge_new_form",
        window: %{on_at_time: "22:00", off_at_time: "09:00", days: ["6", "7"]}
      )
      |> render_submit()

      assert render(view) =~ "Ruhezeit gespeichert."
      assert [_nightly, %{on_minute: 1320, days: [6, 7]}] = Dehumidifying.quiet_windows("fridge")

      assert Switching.rows([%Ziwoas.Plugs.Plug{id: "fridge"}], Clock.now(), "Europe/Berlin")
             |> hd()
             |> Map.fetch!(:entries) == []
    end

    test "crafted Entfeuchtung events do nothing on a heater's page", %{conn: conn} do
      Repo.insert!(%Ziwoas.Heating.Heater{key: "h1", ain: "1", name: "Heizung"})
      {:ok, view, _html} = live(conn, ~p"/switches/heaters/h1")

      render_hook(view, "set_dehumidifying", %{"dehumidifying" => "true"})
      render_hook(view, "save_dehumidifier", %{"dehumidifier" => %{"on_wall_pct" => "80"}})
      render_hook(view, "validate_dehumidifier", %{"dehumidifier" => %{"on_wall_pct" => "80"}})

      assert render(view) =~ "Heizung"
      assert Repo.all(Dehumidifying.Dehumidifier) == []
    end

    test "crafted form values that are no fields do nothing", %{conn: conn} do
      dehumidifying!()
      view = open_page(conn)

      render_hook(view, "save_dehumidifier", %{"dehumidifier" => "80"})
      render_hook(view, "validate_dehumidifier", %{"dehumidifier" => ["80"]})

      assert %{on_wall_pct: 75} = Dehumidifying.get("fridge")
    end

    test "a refused wall factor stays as it was typed, with its comma", %{conn: conn} do
      dehumidifying!()
      view = open_page(conn)

      view
      |> form("#dehumidifier_form", dehumidifier: %{wall_factor: "0,95"})
      |> render_change()

      assert view |> element("#dehumidifier_form") |> render() =~ ~s(value="0,95")
      assert render(view) =~ "Zwischen 0,3 und 0,9 wählen"
    end

    test "edits a Ruhezeit", %{conn: conn} do
      dehumidifying!()
      [window] = Dehumidifying.quiet_windows("fridge")
      view = open_page(conn)
      target = %{"quiet_plug_id" => "fridge", "kind" => "window", "id" => to_string(window.id)}

      render_hook(view, "edit_entry", target)

      view
      |> form("#sw_quiet_fridge_#{window.id}_form", window: %{off_at_time: "07:30"})
      |> render_submit()

      assert [%{id: id, on_minute: 1260, off_minute: 450}] = Dehumidifying.quiet_windows("fridge")
      assert id == window.id
    end

    test "pauses and deletes a Ruhezeit", %{conn: conn} do
      dehumidifying!()
      [window] = Dehumidifying.quiet_windows("fridge")
      view = open_page(conn)
      target = %{"quiet_plug_id" => "fridge", "kind" => "window", "id" => to_string(window.id)}

      render_hook(view, "set_enabled", Map.put(target, "enabled", "false"))
      assert [%{enabled: false}] = Dehumidifying.quiet_windows("fridge")

      assert render_hook(view, "delete_entry", target) =~ "Ruhezeit gelöscht."
      assert Dehumidifying.quiet_windows("fridge") == []
    end
  end
end
