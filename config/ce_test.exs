import Config

import_config "test.exs"

# Plausible Plus: Plausible's own tests are full of visits with a single pageview
config :plausible, :plus_hide_bots_by_default, false
