defmodule Plausible.Repo.Migrations.PlausiblePlusMainGoals do
  # Plausible Plus: goals that count for the conversion rate of a site.
  use Ecto.Migration

  def up do
    execute("""
    CREATE TABLE IF NOT EXISTS plausible_plus.main_goals (
      goal_id BIGINT PRIMARY KEY REFERENCES public.goals(id) ON DELETE CASCADE
    )
    """)
  end

  def down, do: execute("DROP TABLE IF EXISTS plausible_plus.main_goals")
end
