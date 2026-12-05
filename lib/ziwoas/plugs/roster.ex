defmodule Ziwoas.Plugs.Roster do
  @moduledoc false
  alias Ziwoas.Plugs.Plug

  @enforce_keys [:all, :by_id]
  defstruct [:all, :by_id]

  @type t :: %__MODULE__{all: [Plug.t()], by_id: %{String.t() => Plug.t()}}

  @bucket_key_by_role %{producer: :production_w, consumer: :consumption_w}

  @spec new(t | [Plug.t()]) :: t
  def new(%__MODULE__{} = roster), do: roster
  def new(plugs), do: %__MODULE__{all: plugs, by_id: Map.new(plugs, &{&1.id, &1})}

  @spec ids(t) :: [String.t()]
  def ids(%__MODULE__{all: all}), do: Enum.map(all, & &1.id)

  @spec consumers(t) :: [Plug.t()]
  def consumers(roster), do: with_role(roster, :consumer)

  @spec producers(t) :: [Plug.t()]
  def producers(roster), do: with_role(roster, :producer)

  @spec consumer_ids(t) :: [String.t()]
  def consumer_ids(roster), do: roster |> consumers() |> Enum.map(& &1.id)

  @spec producer_ids(t) :: [String.t()]
  def producer_ids(roster), do: roster |> producers() |> Enum.map(& &1.id)

  @doc """
  The plugs whose measurements enter sums and charts. A submeter hangs behind a consumer that
  already measures it: it is measured and switched, never counted.
  """
  @spec counted(t) :: [Plug.t()]
  def counted(%__MODULE__{all: all}), do: Enum.filter(all, &counted_role?(&1.role))

  defp with_role(%__MODULE__{all: all}, role), do: Enum.filter(all, &(&1.role == role))

  @spec find(t, String.t()) :: Plug.t() | nil
  def find(%__MODULE__{by_id: by_id}, plug_id), do: Map.get(by_id, plug_id)

  @spec role_of(t, String.t()) :: Plug.role() | nil
  def role_of(roster, plug_id) do
    case find(roster, plug_id) do
      %Plug{role: role} -> role
      nil -> nil
    end
  end

  @spec counted?(t, String.t()) :: boolean
  def counted?(roster, plug_id), do: counted_role?(role_of(roster, plug_id))

  defp counted_role?(role), do: is_map_key(@bucket_key_by_role, role)

  @spec bucket_key(t, String.t()) :: :production_w | :consumption_w
  def bucket_key(roster, plug_id), do: Map.fetch!(@bucket_key_by_role, role_of(roster, plug_id))

  @doc """
  Producers report feeding in as negative watts; that becomes a positive production. A producer
  drawing power (the inverter charging from the grid, its standby) produces nothing.
  """
  @spec signed_watts(t, String.t(), float) :: float
  def signed_watts(roster, plug_id, watt) do
    if role_of(roster, plug_id) == :producer, do: production_w(watt), else: watt
  end

  @spec production_w(number) :: float
  def production_w(watt), do: max(-watt * 1.0, 0.0)
end
