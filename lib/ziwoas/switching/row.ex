defmodule Ziwoas.Switching.Row do
  @moduledoc false
  alias Ziwoas.Plugs.{Plug, State}
  alias Ziwoas.Switching.{Command, Edges, Schedule}

  @enforce_keys [
    :plug,
    :entries,
    :state,
    :last_command,
    :next_edge,
    :watt,
    :last_seen_ts,
    :offline,
    :now
  ]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          plug: Plug.t(),
          entries: [Schedule.entry()],
          state: State.t() | nil,
          last_command: Command.t() | nil,
          next_edge: Edges.Edge.t() | nil,
          watt: float | nil,
          last_seen_ts: integer | nil,
          offline: boolean,
          now: DateTime.t()
        }

  @spec age(t) :: float | nil
  def age(%__MODULE__{last_seen_ts: nil}), do: nil

  def age(%__MODULE__{last_seen_ts: ts, now: now}),
    do: DateTime.diff(now, DateTime.from_unix!(ts), :microsecond) / 1_000_000

  @spec offline?(t) :: boolean
  def offline?(%__MODULE__{offline: offline}), do: offline

  @spec on?(t) :: boolean
  def on?(%__MODULE__{last_command: command, state: state}) do
    cond do
      command && fresher?(command, state) -> command.action == :on
      state -> state.output
      true -> false
    end
  end

  @doc "Since when the plug is in its state, with the source when a command set it last."
  @spec since(t) :: {DateTime.t(), Command.source() | nil} | nil
  def since(%__MODULE__{last_command: command, state: state}) do
    cond do
      command && fresher?(command, state) -> {command.inserted_at, command.source}
      state && state.updated_at -> {state.updated_at, nil}
      true -> nil
    end
  end

  @doc """
  The latest switch a human made: a manual command, or a relay that changed after the last
  command, switched on the device itself.
  """
  @spec press(t) :: {Command.action(), DateTime.t()} | nil
  def press(%__MODULE__{last_command: command, state: state}) do
    cond do
      switched_on_device?(command, state) -> {action(state.output), state.updated_at}
      command && command.source == :manual -> {command.action, command.inserted_at}
      true -> nil
    end
  end

  defp switched_on_device?(_command, nil), do: false
  defp switched_on_device?(_command, %State{updated_at: nil}), do: false
  defp switched_on_device?(nil, %State{}), do: true

  defp switched_on_device?(command, state), do: not fresher?(command, state)

  defp action(true), do: :on
  defp action(false), do: :off

  defp fresher?(_command, nil), do: true
  defp fresher?(_command, %State{updated_at: nil}), do: true

  defp fresher?(command, state),
    do: DateTime.compare(command.inserted_at, state.updated_at) != :lt

  @doc "On, as far as anyone can tell: switched on and still reporting."
  @spec lit?(t) :: boolean
  def lit?(row), do: on?(row) and not offline?(row)
end
