defmodule Ziwoas.Repo.Migrations.CreateDehumidifying do
  use Ecto.Migration

  def change do
    create table(:dehumidifiers) do
      add :plug_id, :string, null: false
      add :enabled, :boolean, null: false, default: false
      add :enabled_at, :utc_datetime_usec
      add :on_wall_pct, :integer, null: false, default: 75
      add :off_wall_pct, :integer, null: false, default: 70
      add :min_room_pct, :integer, null: false, default: 40
      add :wall_factor, :real, null: false, default: 0.6
      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:dehumidifiers, [:plug_id])

    create table(:dehumidifier_quiet_windows) do
      add :plug_id, :string, null: false
      add :on_minute, :integer, null: false
      add :off_minute, :integer, null: false
      add :days, :text, null: false
      add :enabled, :boolean, null: false, default: true
      timestamps(type: :utc_datetime_usec)
    end

    create index(:dehumidifier_quiet_windows, [:plug_id])
  end
end
