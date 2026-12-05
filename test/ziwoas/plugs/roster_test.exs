defmodule Ziwoas.Plugs.RosterTest do
  use ExUnit.Case, async: true

  alias Ziwoas.Plugs.{Plug, Roster}

  @roster Roster.new([
            %Plug{id: "bkw", name: "BKW", role: :producer},
            %Plug{id: "bike", name: "Rad", role: :consumer},
            %Plug{id: "dryer", name: "Entfeuchter", role: :submeter}
          ])

  test "a submeter is in the roster but neither produces nor consumes" do
    assert Roster.ids(@roster) == ["bkw", "bike", "dryer"]
    assert Roster.consumer_ids(@roster) == ["bike"]
    assert Roster.producer_ids(@roster) == ["bkw"]
    assert Roster.find(@roster, "dryer").role == :submeter
  end

  test "only producers and consumers are counted" do
    assert Enum.map(Roster.counted(@roster), & &1.id) == ["bkw", "bike"]
    assert Roster.counted?(@roster, "bike")
    refute Roster.counted?(@roster, "dryer")
  end

  test "a producer feeding in produces; drawing power it produces nothing" do
    assert Roster.signed_watts(@roster, "bkw", -300.0) == 300.0
    assert Roster.signed_watts(@roster, "bkw", 250.0) == 0.0
    assert Roster.signed_watts(@roster, "bike", 250.0) == 250.0
  end
end
