defmodule Ziwoas.Dehumidifying.ClimateTest do
  use ExUnit.Case, async: true

  alias Ziwoas.Dehumidifying.Climate

  test "the wall lies between balcony and room by the wall factor" do
    assert_in_delta Climate.new(20.0, 50.0, 0.0, 0.6).wall_c, 12.0, 0.001
    assert_in_delta Climate.new(20.0, 50.0, 0.0, 0.5).wall_c, 10.0, 0.001
  end

  test "the Wandfeuchte is the room air's humidity at the wall's temperature" do
    assert_in_delta Climate.new(20.5, 47.0, 0.8, 0.6).wall_pct, 77.5, 0.5
  end

  test "a wall as warm as the room has the room's humidity" do
    assert_in_delta Climate.new(20.0, 50.0, 20.0, 0.6).wall_pct, 50.0, 0.001
  end

  test "a colder balcony makes the wall more humid" do
    assert Climate.new(20.0, 50.0, -5.0, 0.6).wall_pct >
             Climate.new(20.0, 50.0, 5.0, 0.6).wall_pct
  end

  test "without a room or balcony value there is no Wandfeuchte" do
    assert %Climate{wall_c: nil, wall_pct: nil} = Climate.new(20.0, 50.0, nil, 0.6)
    assert %Climate{wall_c: nil, wall_pct: nil} = Climate.new(nil, 50.0, 0.0, 0.6)
    assert %Climate{wall_c: 12.0, wall_pct: nil} = Climate.new(20.0, nil, 0.0, 0.6)
  end
end
