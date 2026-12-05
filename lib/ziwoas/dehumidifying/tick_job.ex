defmodule Ziwoas.Dehumidifying.TickJob do
  @moduledoc false
  @behaviour Ziwoas.Scheduler.Job

  require Logger

  alias Ziwoas.{Clock, Dehumidifying, Switching}
  alias Ziwoas.Dehumidifying.Decision
  alias Ziwoas.Switching.Row

  @impl true
  def perform(opts), do: opts |> Keyword.fetch!(:config) |> tick(Clock.now())

  @spec tick(Ziwoas.Config.t(), DateTime.t()) :: [{String.t(), Decision.t()}]
  def tick(config, now) do
    zone = config.location.timezone
    enabled = Dehumidifying.enabled_plug_ids()

    for plug <- config.plugs, Dehumidifying.eligible?(plug), plug.id in enabled do
      dehumidifier = Dehumidifying.get(plug.id)
      row = Switching.row(plug, now, zone)
      climate = Dehumidifying.climate(config, dehumidifier, now)
      decision = Dehumidifying.decide(dehumidifier, row, climate, zone)

      follow(plug, row, decision)
      {plug.id, decision}
    end
  end

  # A press is the human's; an offline plug hears nothing.
  defp follow(_plug, _row, %Decision{cause: :manual}), do: :ok

  defp follow(plug, row, %Decision{state: state, cause: cause}) do
    if not Row.offline?(row) and Row.on?(row) != (state == :on) do
      with {:error, reason} <- Switching.switch(plug, state, :automation) do
        Logger.warning("Dehumidifying: #{plug.id} #{state} (#{cause}) failed: #{inspect(reason)}")
      end
    end
  end
end
