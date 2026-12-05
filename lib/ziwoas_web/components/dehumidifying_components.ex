defmodule ZiwoasWeb.DehumidifyingComponents do
  @moduledoc "The Entfeuchtung on a plug's page: its switch, what it reads, its thresholds and Ruhezeiten."
  use ZiwoasWeb, :html

  import ZiwoasWeb.ErrorSummary, only: [error_summary: 1]
  import ZiwoasWeb.SwitchesComponents, only: [entries: 1]

  alias Ziwoas.Dehumidifying.{Climate, Decision, Dehumidifier}

  attr :dehumidifier, Dehumidifier, required: true
  attr :climate, Climate, required: true
  attr :decision, :any, required: true, doc: "nil while the Entfeuchtung is off"

  attr :refusals, :integer,
    required: true,
    doc: "how often switching on was refused; each one renders a fresh, unchecked toggle"

  attr :offline, :boolean, default: false, doc: "the plug hears no command"
  attr :form, Phoenix.HTML.Form, required: true
  attr :quiet_entries, :list, required: true
  attr :editor, :map, default: nil
  attr :zone, :string, required: true

  def dehumidifying(assigns) do
    ~H"""
    <section id="dehumidifying" aria-labelledby="dehumidifying_heading">
      <.section_heading id="dehumidifying_heading">Entfeuchtung</.section_heading>
      <.card id="dehumidifying_card" title="Automatik" level={3}>
        <:actions>
          <.form
            for={%{}}
            id="dehumidifying_enabled_form"
            phx-change="set_dehumidifying"
            phx-auto-recover="ignore"
          >
            <.input
              type="toggle"
              id={"dehumidifying_enabled_#{@refusals}"}
              name="dehumidifying"
              phx-mounted={@refusals > 0 && JS.focus()}
              label="Entfeuchtung"
              checked={@dehumidifier.enabled}
              bare
            />
          </.form>
        </:actions>
        <p class="text-sm text-base-content/70" data-dehumidifying-status>
          {cond do
            is_nil(@decision) ->
              "Schaltet einen Luftentfeuchter an dieser Steckdose nach der Feuchte an der Außenwand."

            @offline ->
              "Pausiert: die Steckdose ist nicht erreichbar."

            true ->
              status(@decision, @dehumidifier, @zone)
          end}
        </p>
      </.card>

      <div :if={@dehumidifier.enabled} class="mt-4 flex flex-col gap-6">
        <div class="setzkasten-stat-grid grid grid-cols-2 gap-3" id="dehumidifying_climate">
          <.stat
            label="Wandfeuchte"
            value={number(@climate.wall_pct && min(@climate.wall_pct, 100))}
            unit="%"
            desc={"ein ab #{@dehumidifier.on_wall_pct} %"}
            size={:sm}
            data-wall-pct
          />
          <.stat
            label="Wand geschätzt"
            value={number(@climate.wall_c, precision: 1)}
            unit="°C"
            desc="zum Vergleich mit der Messung"
            size={:sm}
            data-wall-c
          />
          <.stat
            label="Raum"
            value={number(@climate.room_c, precision: 1)}
            unit="°C"
            desc={"#{number(@climate.room_pct, unit: "%")} Feuchte"}
            size={:sm}
          />
          <.stat
            label="Balkon"
            value={number(@climate.outdoor_c, precision: 1)}
            unit="°C"
            size={:sm}
          />
        </div>

        <div>
          <.section_heading id="dehumidifying_thresholds_heading" level={3} size={:sm}>
            Schwellen
          </.section_heading>
          <.form
            for={@form}
            id="dehumidifier_form"
            phx-hook="Setzkasten.Components.Forms.FocusInvalid"
            phx-change="validate_dehumidifier"
            phx-submit="save_dehumidifier"
          >
            <.error_summary id="dehumidifier_form_errors" form={@form} class="mb-4" />
            <div class="grid grid-cols-2 gap-4">
              <.input
                field={@form[:on_wall_pct]}
                label="Einschalten ab Wandfeuchte"
                suffix="%"
                numeric
                inputmode="numeric"
                required
              />
              <.input
                field={@form[:off_wall_pct]}
                label="Ausschalten bei Wandfeuchte"
                suffix="%"
                numeric
                inputmode="numeric"
                required
              />
              <.input
                field={@form[:min_room_pct]}
                label="Nie unter Raumfeuchte"
                suffix="%"
                numeric
                inputmode="numeric"
                required
              />
              <.input
                field={@form[:wall_factor]}
                value={decimal_comma(@form[:wall_factor].value)}
                label="Wandfaktor"
                numeric
                inputmode="decimal"
                help="0 = Wand so kalt wie draußen, 1 = so warm wie der Raum."
                required
              />
            </div>
            <.action_bar>
              <.button type="submit" variant={:primary} phx-disable-with="Speichert …">
                Speichern
              </.button>
            </.action_bar>
          </.form>
        </div>

        <div id="dehumidifying_quiet">
          <.section_heading id="dehumidifying_quiet_heading" level={3} size={:sm}>
            Ruhezeit
          </.section_heading>
          <.entries
            owner={{:quiet, @dehumidifier.plug_id}}
            singles={false}
            entries={@quiet_entries}
            editor={@editor}
          />
          <p class="mt-3 text-sm text-base-content/70">
            In der Ruhezeit schaltet die Entfeuchtung nie ein und schaltet einen laufenden
            Entfeuchter ab.
          </p>
        </div>
      </div>
    </section>
    """
  end

  defp decimal_comma(value) when is_float(value),
    do: value |> Float.to_string() |> String.replace(".", ",")

  defp decimal_comma(value) when is_binary(value), do: String.replace(value, ".", ",")
  defp decimal_comma(value), do: value

  defp status(%Decision{cause: :manual, until: until}, _settings, zone),
    do: "Manuell geschaltet, die Entfeuchtung übernimmt um #{clock(until, zone)} wieder."

  defp status(%Decision{cause: :quiet, until: until}, _settings, zone),
    do: "Ruhezeit bis #{clock(until, zone)}."

  defp status(%Decision{cause: :no_reading}, _settings, _zone),
    do: "Pausiert: kein frischer Messwert aus Raum oder vom Balkon."

  defp status(%Decision{cause: :dry_room}, settings, _zone),
    do:
      "Pausiert: die Raumluft ist trocken genug, unter #{settings.min_room_pct} % trocknet sie nicht."

  defp status(%Decision{state: :on}, settings, _zone),
    do: "Läuft, bis die Wandfeuchte auf #{settings.off_wall_pct} % fällt."

  defp status(%Decision{state: :off}, settings, _zone),
    do: "Wartet, schaltet ab #{settings.on_wall_pct} % Wandfeuchte ein."
end
